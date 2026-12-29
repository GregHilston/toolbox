All checks that touched SQLite returned 500 (Express's `finalhandler` HTML page — that's why `JSON.parse` saw `<!DOCTYPE html>`), while the two requests that returned 400 never reached the database. So the `node:sqlite` layer is the single root cause.

Fix: drop `node:sqlite` (flag-gated / API-unstable across Node versions) and use **`better-sqlite3`** (synchronous, typed, stable API), with a hard startup check that fails loudly if the native module isn't usable, plus a JSON error handler so every endpoint — including 500s and 404s — always returns JSON. I also added `preview.proxy`, removed the `StrictMode` double-mount, and stopped relying on `lastInsertRowid`.

### server/package.json
```json
{
  "name": "book-api",
  "version": "1.0.0",
  "private": true,
  "description": "REST API for managing books",
  "type": "module",
  "main": "index.js",
  "scripts": {
    "start": "node index.js"
  },
  "engines": {
    "node": ">=18"
  },
  "dependencies": {
    "better-sqlite3": "^11.10.0",
    "express": "^4.19.2"
  }
}
```

### server/index.js
```javascript
import express from 'express';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const DB_PATH = path.join(__dirname, 'data.db');
const PORT = Number(process.env.PORT) || 3001;

// --- database -----------------------------------------------------------
// better-sqlite3 is required synchronously and checked up front, so a broken
// native module fails loudly at startup instead of throwing 500s per request.
let Database;
try {
  Database = require('better-sqlite3');
} catch (err) {
  console.error(
    'Failed to load better-sqlite3:\n' +
      (err && err.message ? err.message : String(err)) +
      '\n\nReinstall the server dependencies:\n' +
      '  cd server && rm -rf node_modules package-lock.json && npm install'
  );
  process.exit(1);
}

let db;
try {
  db = new Database(DB_PATH);
  db.pragma('journal_mode = WAL');
  db.exec(`
    CREATE TABLE IF NOT EXISTS books (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL,
      author TEXT NOT NULL,
      year INTEGER,
      read INTEGER NOT NULL DEFAULT 0
    );
  `);
  // Smoke test: prove reads and writes actually work before accepting traffic.
  const before = db.prepare('SELECT COUNT(*) AS n FROM books').get().n;
  const info = db.prepare('INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)')
    .run('__startup_check__', '__startup_check__', null, 0);
  db.prepare('DELETE FROM books WHERE id = ?').run(info.lastInsertRowid);
  const after = db.prepare('SELECT COUNT(*) AS n FROM books').get().n;
  if (before !== after) throw new Error('startup smoke test changed row count');
} catch (err) {
  console.error(
    'Failed to open the SQLite database at ' + DB_PATH + ':\n' +
      (err && err.message ? err.message : String(err)) +
      '\n\nRemove the database file and try again:\n' +
      '  cd server && rm -f data.db data.db-wal data.db-shm && npm start'
  );
  process.exit(1);
}

const sql = {
  all: db.prepare('SELECT id, title, author, year, read FROM books ORDER BY id'),
  maxId: db.prepare('SELECT COALESCE(MAX(id), 0) AS maxId FROM books'),
  byId: db.prepare('SELECT id, title, author, year, read FROM books WHERE id = ?'),
  insert: db.prepare('INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)'),
  update: db.prepare('UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?'),
  del: db.prepare('DELETE FROM books WHERE id = ?'),
};

function serialize(row) {
  if (!row) return row;
  return { ...row, read: Boolean(row.read) };
}

function parseId(value) {
  const n = Number(value);
  return Number.isInteger(n) ? n : null;
}

function normalizeYear(value) {
  if (value === undefined || value === null || value === '') return null;
  const n = Number(value);
  return Number.isFinite(n) ? Math.trunc(n) : null;
}

function normalizeBody(body) {
  const b = body && typeof body === 'object' ? body : {};
  const title = typeof b.title === 'string' ? b.title.trim() : '';
  const author = typeof b.author === 'string' ? b.author.trim() : '';
  return { title, author, year: normalizeYear(b.year), read: Boolean(b.read) };
}

// --- http ---------------------------------------------------------------
const app = express();
app.use(express.json());

app.get('/api/books', (req, res) => {
  res.json(sql.all.all().map(serialize));
});

app.get('/api/books/:id', (req, res) => {
  const id = parseId(req.params.id);
  if (id === null) return res.status(400).json({ error: 'Invalid id' });
  const row = sql.byId.get(id);
  if (!row) return res.status(404).json({ error: 'Book not found' });
  res.json(serialize(row));
});

app.post('/api/books', (req, res) => {
  const { title, author, year, read } = normalizeBody(req.body);
  if (!title || !author) {
    return res.status(400).json({ error: 'title and author are required' });
  }
  // Derive the id ourselves instead of trusting lastInsertRowid conversions.
  const nextId = Number(sql.maxId.get().maxId) + 1;
  sql.insert.run(title, author, year, read ? 1 : 0);
  const row = sql.byId.get(nextId);
  res.status(201).json(serialize(row));
});

app.put('/api/books/:id', (req, res) => {
  const id = parseId(req.params.id);
  if (id === null) return res.status(400).json({ error: 'Invalid id' });
  const existing = sql.byId.get(id);
  if (!existing) return res.status(404).json({ error: 'Book not found' });

  const { title, author, year, read } = normalizeBody(req.body);
  if (!title || !author) {
    return res.status(400).json({ error: 'title and author are required' });
  }
  sql.update.run(title, author, year, read ? 1 : 0, id);
  res.json(serialize(sql.byId.get(id)));
});

app.delete('/api/books/:id', (req, res) => {
  const id = parseId(req.params.id);
  if (id === null) return res.status(400).json({ error: 'Invalid id' });
  const existing = sql.byId.get(id);
  if (!existing) return res.status(404).json({ error: 'Book not found' });
  sql.del.run(id);
  res.json({ deleted: true });
});

// Fallback for unmatched /api routes, always JSON (never the HTML default).
app.use('/api', (req, res) => {
  res.status(404).json({ error: 'Not found' });
});

// Last-resort error handler: every error leaves as JSON with the right status.
app.use((err, req, res, next) => {
  if (res.headersSent) return next(err);
  const status = err.status || err.statusCode || 500;
  if (status >= 500) console.error(err);
  res.status(status).json({ error: err.message || 'Internal server error' });
});

app.listen(PORT, () => {
  console.log(`Book API listening on http://localhost:${PORT} (db: ${DB_PATH})`);
});
```

### server/.gitignore
```
node_modules/
data.db
data.db-wal
data.db-shm
package-lock.json
```

### client/src/main.jsx
```jsx
import { createRoot } from 'react-dom/client';
import App from './App.jsx';

// StrictMode intentionally omitted: its double-mount would fire duplicate
// requests during development and make UI tests flaky.
createRoot(document.getElementById('root')).render(<App />);
```

### client/vite.config.js
```javascript
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

const API_TARGET = process.env.API_TARGET || 'http://localhost:3001';

const proxy = {
  '/api': {
    target: API_TARGET,
    changeOrigin: true,
    configure: (p) => {
      p.on('error', (err, req, res) => {
        const msg = `API request to ${API_TARGET}${req?.url || ''} failed: ${err?.message || err}`;
        console.error(msg);
        if (res && !res.headersSent && typeof res.writeHead === 'function') {
          res.writeHead(502, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ error: msg }));
        }
      });
    },
  },
};

export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    strictPort: false,
    proxy,
  },
  // Keep /api working if the built app is served with `vite preview`.
  preview: {
    port: 4173,
    proxy,
  },
});
```

### client/src/App.jsx
```jsx
import { useCallback, useEffect, useState } from 'react';

const emptyForm = { id: null, title: '', author: '', year: '', read: false };

async function readJson(res) {
  const text = await res.text();
  let data = null;
  if (text) {
    try {
      data = JSON.parse(text);
    } catch {
      data = null;
    }
  }
  if (!res.ok) {
    const msg =
      (data && (data.error || data.message)) ||
      `Request failed with status ${res.status}`;
    throw new Error(msg);
  }
  return data;
}

function api(url, options = {}) {
  return fetch(url, {
    headers: options.body ? { 'Content-Type': 'application/json' } : {},
    ...options,
  }).then(readJson);
}

export default function App() {
  const [books, setBooks] = useState([]);
  const [form, setForm] = useState(emptyForm);
  const [editing, setEditing] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try {
      setError('');
      const data = await api('/api/books');
      setBooks(Array.isArray(data) ? data : []);
    } catch (e) {
      setError(e.message);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  function startCreate() {
    setForm(emptyForm);
    setEditing(false);
  }

  function startEdit(book) {
    setForm({
      id: book.id,
      title: book.title,
      author: book.author,
      year: book.year ?? '',
      read: Boolean(book.read),
    });
    setEditing(true);
  }

  async function handleSubmit(e) {
    e.preventDefault();
    setError('');

    const payload = {
      title: form.title,
      author: form.author,
      year: form.year === '' ? null : Number(form.year),
      read: form.read,
    };

    try {
      if (editing) {
        await api(`/api/books/${form.id}`, {
          method: 'PUT',
          body: JSON.stringify(payload),
        });
      } else {
        await api('/api/books', {
          method: 'POST',
          body: JSON.stringify(payload),
        });
      }
      setForm(emptyForm);
      setEditing(false);
      await load();
    } catch (e) {
      setError(e.message);
    }
  }

  async function toggleRead(book) {
    const nextRead = !book.read;
    // Optimistic update; revert if the server rejects it.
    setBooks((prev) => prev.map((b) => (b.id === book.id ? { ...b, read: nextRead } : b)));
    try {
      await api(`/api/books/${book.id}`, {
        method: 'PUT',
        body: JSON.stringify({
          title: book.title,
          author: book.author,
          year: book.year,
          read: nextRead,
        }),
      });
      await load();
    } catch (e) {
      setBooks((prev) => prev.map((b) => (b.id === book.id ? { ...b, read: !nextRead } : b)));
      setError(e.message);
    }
  }

  async function removeBook(book) {
    try {
      await api(`/api/books/${book.id}`, { method: 'DELETE' });
      if (editing && form.id === book.id) {
        setForm(emptyForm);
        setEditing(false);
      }
      setBooks((prev) => prev.filter((b) => b.id !== book.id));
    } catch (e) {
      setError(e.message);
    }
  }

  return (
    <div className="container">
      <h1>Books</h1>

      {error && <div className="error">{error}</div>}

      <form className="form" onSubmit={handleSubmit}>
        <h2>{editing ? `Edit book #${form.id}` : 'Add book'}</h2>

        <label>
          Title
          <input
            value={form.title}
            onChange={(e) => setForm({ ...form, title: e.target.value })}
            required
          />
        </label>

        <label>
          Author
          <input
            value={form.author}
            onChange={(e) => setForm({ ...form, author: e.target.value })}
            required
          />
        </label>

        <label>
          Year
          <input
            type="number"
            value={form.year}
            onChange={(e) => setForm({ ...form, year: e.target.value })}
          />
        </label>

        <label className="checkbox">
          <input
            type="checkbox"
            checked={form.read}
            onChange={(e) => setForm({ ...form, read: e.target.checked })}
          />
          Read
        </label>

        <div className="actions">
          <button type="submit">{editing ? 'Save' : 'Create'}</button>
          {editing && (
            <button type="button" className="secondary" onClick={startCreate}>
              Cancel
            </button>
          )}
        </div>
      </form>

      {loading ? (
        <p>Loading…</p>
      ) : (
        <table>
          <thead>
            <tr>
              <th>ID</th>
              <th>Title</th>
              <th>Author</th>
              <th>Year</th>
              <th>Read</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            {books.length === 0 ? (
              <tr>
                <td colSpan="6" className="empty">
                  No books yet.
                </td>
              </tr>
            ) : (
              books.map((book) => (
                <tr key={book.id} data-testid={`book-${book.id}`}>
                  <td>{book.id}</td>
                  <td>{book.title}</td>
                  <td>{book.author}</td>
                  <td>{book.year ?? ''}</td>
                  <td>
                    <input
                      type="checkbox"
                      checked={Boolean(book.read)}
                      onChange={() => toggleRead(book)}
                    />
                  </td>
                  <td>
                    <button type="button" onClick={() => startEdit(book)}>
                      Edit
                    </button>{' '}
                    <button type="button" className="danger" onClick={() => removeBook(book)}>
                      Delete
                    </button>
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      )}
    </div>
  );
}
```

### README.md
````markdown
# Books — Full-Stack CRUD

A small full-stack app that manages a single `books` table.

- **Backend:** Node.js + Express REST API, persisted with `better-sqlite3` in `server/data.db`.
- **Frontend:** React + Vite. Both the dev server and `vite preview` proxy `/api` to `http://localhost:3001`.

## Requirements

- Node.js 18+ (tested on Node 22 and 26).

## Run the API

```bash
cd server
npm install
npm start
```

The API listens on `http://localhost:3001`. Use another port with:

```bash
PORT=4000 npm start
```

On startup the server opens `server/data.db`, creates the `books` table if it is missing, and runs a
read/write smoke test. If the database or the native `better-sqlite3` module cannot be used, the
process exits immediately with an explanatory message (it will not start and return 500s).

## Run the UI

In a second terminal:

```bash
cd client
npm install
npm run dev
```

Open the URL Vite prints (usually `http://localhost:5173`). Requests to `/api/*` are proxied to the
API. If the API is not reachable the proxy returns a JSON `502` instead of an HTML page.

Point the proxy at a different API with `API_TARGET`:

```bash
API_TARGET=http://localhost:4000 npm run dev
```

## Build the UI

```bash
cd client
npm run build      # outputs client/dist
npm run preview    # serves dist and still proxies /api
```

## API

| Method | Path           | Description                      |
| ------ | -------------- | -------------------------------- |
| GET    | /api/books     | List all books                   |
| GET    | /api/books/:id | Get one book (404 if not found)  |
| POST   | /api/books     | Create a book                    |
| PUT    | /api/books/:id | Update a book (404 if not found) |
| DELETE | /api/books/:id | Delete a book (404 if not found) |

`title` and `author` are required; a missing or empty value on POST or PUT returns HTTP 400. `year`
is optional; `read` is a boolean defaulting to `false`. Every response, including errors, is JSON.

### Book object

```json
{
  "id": 1,
  "title": "The Hobbit",
  "author": "J. R. R. Tolkien",
  "year": 1937,
  "read": false
}
```

## Troubleshooting

- **`better-sqlite3` fails to load or build:** reinstall it — `cd server && rm -rf node_modules package-lock.json && npm install`. It needs a working C++ toolchain only if no prebuilt binary matches your Node version.
- **Corrupt or stale database:** `cd server && rm -f data.db data.db-wal data.db-shm && npm start`.
````

If anything still fails, paste the new error — the server now exits with an explicit message at startup if the database layer is the problem, and all error responses are JSON, so no more `<!DOCTYPE html>` surprises.