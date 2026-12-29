### README.md
```md
# Book Manager — Full-Stack CRUD App

A small full-stack CRUD app that manages a single `books` table
(`id`, `title`, `author`, `year`, `read`).

- **Backend:** Node.js (built-in `node:http` + built-in `node:sqlite`, zero dependencies)
  storing data in `server/data.db`. The database file is created automatically on first run.
- **Frontend:** React + Vite. The dev server proxies `/api` to `http://localhost:3001`.

## Requirements

- Node.js 26 (uses the built-in `node:sqlite` module, so there are no native dependencies)

## Run the API

```bash
cd server
npm install
npm start
```

The API listens on `http://localhost:3001` (override with the `PORT` environment variable).

## Run the UI

In a second terminal:

```bash
cd client
npm install
npm run dev
```

Open http://localhost:5173. The Vite dev server proxies `/api` requests to the API.

## API endpoints

| Method | Path              | Description                          |
| ------ | ----------------- | ------------------------------------ |
| GET    | /api/books        | List all books                       |
| GET    | /api/books/:id    | Get one book                         |
| POST   | /api/books        | Create a book                        |
| PUT    | /api/books/:id    | Update a book                        |
| DELETE | /api/books/:id    | Delete a book                        |

`title` and `author` are required; missing or empty values return HTTP 400.
Unknown ids return HTTP 404.

## Build the UI for production

```bash
cd client
npm run build
```
```

### server/package.json
```json
{
  "name": "books-api",
  "version": "1.0.0",
  "description": "Zero-dependency REST API for the books table, backed by built-in node:sqlite",
  "type": "module",
  "main": "server.js",
  "scripts": {
    "start": "node server.js"
  },
  "engines": {
    "node": ">=22.5.0"
  }
}
```

### server/server.js
```js
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const dbPath = path.join(__dirname, 'data.db');

const db = new DatabaseSync(dbPath);

db.exec(`
  CREATE TABLE IF NOT EXISTS books (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    author TEXT NOT NULL,
    year INTEGER,
    read INTEGER NOT NULL DEFAULT 0
  );
`);

const stmtList = db.prepare('SELECT id, title, author, year, read FROM books ORDER BY id');
const stmtGet = db.prepare('SELECT id, title, author, year, read FROM books WHERE id = ?');
const stmtInsert = db.prepare('INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)');
const stmtUpdate = db.prepare('UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?');
const stmtDelete = db.prepare('DELETE FROM books WHERE id = ?');

const PORT = Number(process.env.PORT) || 3001;

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type'
};

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
    ...CORS_HEADERS
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 1_000_000) {
        reject(new Error('Request body too large'));
        req.destroy();
      }
    });
    req.on('end', () => resolve(data));
    req.on('error', reject);
  });
}

async function parseJsonBody(req) {
  let raw;
  try {
    raw = await readBody(req);
  } catch {
    return { error: 'Failed to read request body' };
  }
  if (raw.trim() === '') return { error: 'Request body must be valid JSON' };
  try {
    return { body: JSON.parse(raw) };
  } catch {
    return { error: 'Request body must be valid JSON' };
  }
}

function rowToBook(row) {
  if (!row) return null;
  return {
    id: Number(row.id),
    title: row.title,
    author: row.author,
    year: row.year === null || row.year === undefined ? null : Number(row.year),
    read: Boolean(row.read)
  };
}

function parseBookPayload(body) {
  if (typeof body !== 'object' || body === null || Array.isArray(body)) {
    return { error: 'Request body must be a JSON object' };
  }

  const title = typeof body.title === 'string' ? body.title.trim() : '';
  if (!title) return { error: 'title is required' };

  const author = typeof body.author === 'string' ? body.author.trim() : '';
  if (!author) return { error: 'author is required' };

  let year = null;
  if (body.year !== undefined && body.year !== null && body.year !== '') {
    const parsed = Number(body.year);
    if (!Number.isInteger(parsed)) return { error: 'year must be an integer' };
    year = parsed;
  }

  let read = false;
  if (body.read !== undefined) {
    if (typeof body.read !== 'boolean') return { error: 'read must be a boolean' };
    read = body.read;
  }

  return { book: { title, author, year, read } };
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
    const pathname = url.pathname.replace(/\/+$/, '') || '/';
    const idMatch = pathname.match(/^\/api\/books\/(\d+)$/);

    if (req.method === 'OPTIONS') {
      res.writeHead(204, CORS_HEADERS);
      res.end();
      return;
    }

    if (pathname === '/api/books') {
      if (req.method === 'GET') {
        sendJson(res, 200, stmtList.all().map(rowToBook));
        return;
      }
      if (req.method === 'POST') {
        const parsed = await parseJsonBody(req);
        if (parsed.error) return sendJson(res, 400, { error: parsed.error });
        const result = parseBookPayload(parsed.body);
        if (result.error) return sendJson(res, 400, { error: result.error });
        const { title, author, year, read } = result.book;
        const info = stmtInsert.run(title, author, year, read ? 1 : 0);
        const created = rowToBook(stmtGet.get(Number(info.lastInsertRowid)));
        sendJson(res, 201, created);
        return;
      }
      sendJson(res, 405, { error: `Method ${req.method} not allowed` });
      return;
    }

    if (idMatch) {
      const id = Number(idMatch[1]);

      if (req.method === 'GET') {
        const row = stmtGet.get(id);
        if (!row) return sendJson(res, 404, { error: `Book ${id} not found` });
        sendJson(res, 200, rowToBook(row));
        return;
      }

      if (req.method === 'PUT') {
        if (!stmtGet.get(id)) return sendJson(res, 404, { error: `Book ${id} not found` });
        const parsed = await parseJsonBody(req);
        if (parsed.error) return sendJson(res, 400, { error: parsed.error });
        const result = parseBookPayload(parsed.body);
        if (result.error) return sendJson(res, 400, { error: result.error });
        const { title, author, year, read } = result.book;
        stmtUpdate.run(title, author, year, read ? 1 : 0, id);
        sendJson(res, 200, rowToBook(stmtGet.get(id)));
        return;
      }

      if (req.method === 'DELETE') {
        if (!stmtGet.get(id)) return sendJson(res, 404, { error: `Book ${id} not found` });
        stmtDelete.run(id);
        sendJson(res, 200, { message: `Book ${id} deleted` });
        return;
      }

      sendJson(res, 405, { error: `Method ${req.method} not allowed` });
      return;
    }

    sendJson(res, 404, { error: 'Not found' });
  } catch (err) {
    console.error('Unhandled server error:', err);
    if (!res.headersSent) sendJson(res, 500, { error: 'Internal server error' });
  }
});

server.listen(PORT, () => {
  console.log(`Books API listening on http://localhost:${PORT} (database: ${dbPath})`);
});
```

### client/package.json
```json
{
  "name": "books-client",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "scripts": {
    "dev": "vite",
    "build": "vite build",
    "preview": "vite preview"
  },
  "dependencies": {
    "react": "^19.1.0",
    "react-dom": "^19.1.0"
  },
  "devDependencies": {
    "@vitejs/plugin-react": "^4.4.1",
    "vite": "^6.0.0"
  },
  "engines": {
    "node": ">=20.19.0"
  }
}
```

### client/vite.config.js
```js
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    proxy: {
      '/api': 'http://localhost:3001'
    }
  }
});
```

### client/index.html
```html
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>Book Manager</title>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.jsx"></script>
  </body>
</html>
```

### client/src/main.jsx
```jsx
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import App from './App.jsx';
import './styles.css';

createRoot(document.getElementById('root')).render(
  <StrictMode>
    <App />
  </StrictMode>
);
```

### client/src/App.jsx
```jsx
import { useEffect, useState } from 'react';

const EMPTY_FORM = { title: '', author: '', year: '' };

async function fetchJson(url, options) {
  const res = await fetch(url, options);
  let body = null;
  try {
    body = await res.json();
  } catch {
    body = null;
  }
  if (!res.ok) {
    const message = body && body.error ? body.error : `Request failed (HTTP ${res.status})`;
    throw new Error(message);
  }
  return body;
}

export default function App() {
  const [books, setBooks] = useState([]);
  const [form, setForm] = useState(EMPTY_FORM);
  const [editingId, setEditingId] = useState(null);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let cancelled = false;
    fetchJson('/api/books')
      .then((data) => {
        if (!cancelled) setBooks(data);
      })
      .catch((err) => {
        if (!cancelled) setError(err.message);
      })
      .finally(() => {
        if (!cancelled) setLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, []);

  async function handleSubmit(event) {
    event.preventDefault();
    setError('');
    const payload = {
      title: form.title,
      author: form.author,
      year: String(form.year).trim() === '' ? null : Number(form.year)
    };
    try {
      if (editingId === null) {
        await fetchJson('/api/books', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload)
        });
      } else {
        await fetchJson(`/api/books/${editingId}`, {
          method: 'PUT',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload)
        });
      }
      setBooks(await fetchJson('/api/books'));
      setForm(EMPTY_FORM);
      setEditingId(null);
    } catch (err) {
      setError(err.message);
    }
  }

  function startEdit(book) {
    setError('');
    setEditingId(book.id);
    setForm({
      title: book.title,
      author: book.author,
      year: book.year === null || book.year === undefined ? '' : String(book.year)
    });
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }

  function cancelEdit() {
    setEditingId(null);
    setForm(EMPTY_FORM);
    setError('');
  }

  async function toggleRead(book) {
    setError('');
    try {
      const updated = await fetchJson(`/api/books/${book.id}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          title: book.title,
          author: book.author,
          year: book.year,
          read: !book.read
        })
      });
      setBooks((current) => current.map((b) => (b.id === updated.id ? updated : b)));
    } catch (err) {
      setError(err.message);
    }
  }

  async function handleDelete(book) {
    setError('');
    try {
      await fetchJson(`/api/books/${book.id}`, { method: 'DELETE' });
      setBooks((current) => current.filter((b) => b.id !== book.id));
      if (editingId === book.id) cancelEdit();
    } catch (err) {
      setError(err.message);
    }
  }

  return (
    <main className="container">
      <h1>Book Manager</h1>

      <section className="card">
        <h2>{editingId === null ? 'Add a book' : `Editing book #${editingId}`}</h2>
        <form onSubmit={handleSubmit} className="book-form">
          <label>
            Title *
            <input
              value={form.title}
              onChange={(e) => setForm({ ...form, title: e.target.value })}
              placeholder="Book title"
              required
            />
          </label>
          <label>
            Author *
            <input
              value={form.author}
              onChange={(e) => setForm({ ...form, author: e.target.value })}
              placeholder="Author name"
              required
            />
          </label>
          <label>
            Year
            <input
              type="number"
              value={form.year}
              onChange={(e) => setForm({ ...form, year: e.target.value })}
              placeholder="e.g. 1999"
            />
          </label>
          <div className="form-actions">
            <button type="submit">{editingId === null ? 'Add book' : 'Save changes'}</button>
            {editingId !== null && (
              <button type="button" className="secondary" onClick={cancelEdit}>
                Cancel
              </button>
            )}
          </div>
        </form>
      </section>

      {error && <p className="error">{error}</p>}

      <section className="card">
        <h2>Books ({books.length})</h2>
        {loading ? (
          <p>Loading books…</p>
        ) : books.length === 0 ? (
          <p>No books yet. Add one above.</p>
        ) : (
          <table>
            <thead>
              <tr>
                <th>#</th>
                <th>Title</th>
                <th>Author</th>
                <th>Year</th>
                <th>Read</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {books.map((book) => (
                <tr key={book.id} className={editingId === book.id ? 'editing' : undefined}>
                  <td>{book.id}</td>
                  <td>{book.title}</td>
                  <td>{book.author}</td>
                  <td>{book.year ?? ''}</td>
                  <td>
                    <input
                      type="checkbox"
                      checked={book.read}
                      onChange={() => toggleRead(book)}
                      aria-label={`Mark "${book.title}" as ${book.read ? 'unread' : 'read'}`}
                    />
                  </td>
                  <td className="actions">
                    <button type="button" onClick={() => startEdit(book)}>
                      Edit
                    </button>
                    <button type="button" className="danger" onClick={() => handleDelete(book)}>
                      Delete
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </section>
    </main>
  );
}
```

### client/src/styles.css
```css
* {
  box-sizing: border-box;
}

body {
  margin: 0;
  font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  background: #f3f5f9;
  color: #1c2333;
}

.container {
  max-width: 900px;
  margin: 0 auto;
  padding: 2rem 1rem 4rem;
}

h1 {
  margin: 0 0 1.5rem;
}

h2 {
  margin: 0 0 1rem;
  font-size: 1.15rem;
}

.card {
  background: #fff;
  border: 1px solid #e2e6ef;
  border-radius: 10px;
  padding: 1.25rem;
  margin-bottom: 1.5rem;
  box-shadow: 0 1px 3px rgba(16, 24, 40, 0.06);
}

.book-form {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(180px, 1fr));
  gap: 0.9rem;
  align-items: end;
}

.book-form label {
  display: flex;
  flex-direction: column;
  gap: 0.3rem;
  font-size: 0.85rem;
  font-weight: 600;
}

.book-form input {
  padding: 0.5rem 0.6rem;
  border: 1px solid #cbd2e0;
  border-radius: 6px;
  font-size: 0.95rem;
}

.book-form input:focus {
  outline: 2px solid #4f7cff;
  outline-offset: 1px;
  border-color: #4f7cff;
}

.form-actions {
  display: flex;
  gap: 0.5rem;
}

button {
  padding: 0.5rem 0.9rem;
  border: none;
  border-radius: 6px;
  background: #2f6bff;
  color: #fff;
  font-size: 0.9rem;
  font-weight: 600;
  cursor: pointer;
}

button:hover {
  filter: brightness(1.08);
}

button.secondary {
  background: #e6eaf2;
  color: #1c2333;
}

button.danger {
  background: #e5484d;
}

table {
  width: 100%;
  border-collapse: collapse;
}

th,
td {
  text-align: left;
  padding: 0.55rem 0.6rem;
  border-bottom: 1px solid #edf0f6;
  font-size: 0.95rem;
}

th {
  font-size: 0.8rem;
  text-transform: uppercase;
  letter-spacing: 0.04em;
  color: #5b6478;
}

tr.editing td {
  background: #f0f5ff;
}

td.actions {
  display: flex;
  gap: 0.4rem;
}

td.actions button {
  padding: 0.35rem 0.7rem;
  font-size: 0.8rem;
}

input[type='checkbox'] {
  width: 1.05rem;
  height: 1.05rem;
  cursor: pointer;
}

.error {
  background: #fdecec;
  border: 1px solid #f5b5b7;
  color: #b3261e;
  border-radius: 8px;
  padding: 0.7rem 1rem;
}
```