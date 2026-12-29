Marian, here is the complete app. All files are listed below.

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
    "express": "^4.19.2"
  }
}
```

### server/index.js
```javascript
import express from 'express';
import { DatabaseSync } from 'node:sqlite';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const DB_PATH = path.join(__dirname, 'data.db');

const db = new DatabaseSync(DB_PATH);

db.exec(`
  CREATE TABLE IF NOT EXISTS books (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    author TEXT NOT NULL,
    year INTEGER,
    read INTEGER NOT NULL DEFAULT 0
  );
`);

const stmts = {
  all: db.prepare('SELECT id, title, author, year, read FROM books ORDER BY id'),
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

function normalizeBody(body) {
  const b = body && typeof body === 'object' ? body : {};
  const title = typeof b.title === 'string' ? b.title.trim() : '';
  const author = typeof b.author === 'string' ? b.author.trim() : '';
  const year =
    b.year === undefined || b.year === null || b.year === ''
      ? null
      : Number(b.year);
  const read = Boolean(b.read);
  return { title, author, year, read };
}

const app = express();
app.use(express.json());

// GET /api/books
app.get('/api/books', (req, res) => {
  const rows = stmts.all.all();
  res.json(rows.map(serialize));
});

// GET /api/books/:id
app.get('/api/books/:id', (req, res) => {
  const id = parseId(req.params.id);
  if (id === null) return res.status(400).json({ error: 'Invalid id' });
  const row = stmts.byId.get(id);
  if (!row) return res.status(404).json({ error: 'Book not found' });
  res.json(serialize(row));
});

// POST /api/books
app.post('/api/books', (req, res) => {
  const { title, author, year, read } = normalizeBody(req.body);
  if (!title || !author) {
    return res.status(400).json({ error: 'title and author are required' });
  }
  const info = stmts.insert.run(title, author, year, read ? 1 : 0);
  const row = stmts.byId.get(Number(info.lastInsertRowid));
  res.status(201).json(serialize(row));
});

// PUT /api/books/:id
app.put('/api/books/:id', (req, res) => {
  const id = parseId(req.params.id);
  if (id === null) return res.status(400).json({ error: 'Invalid id' });
  const existing = stmts.byId.get(id);
  if (!existing) return res.status(404).json({ error: 'Book not found' });

  const { title, author, year, read } = normalizeBody(req.body);
  if (!title || !author) {
    return res.status(400).json({ error: 'title and author are required' });
  }
  stmts.update.run(title, author, year, read ? 1 : 0, id);
  const row = stmts.byId.get(id);
  res.json(serialize(row));
});

// DELETE /api/books/:id
app.delete('/api/books/:id', (req, res) => {
  const id = parseId(req.params.id);
  if (id === null) return res.status(400).json({ error: 'Invalid id' });
  const existing = stmts.byId.get(id);
  if (!existing) return res.status(404).json({ error: 'Book not found' });
  stmts.del.run(id);
  res.json({ deleted: true });
});

const PORT = Number(process.env.PORT) || 3001;

app.listen(PORT, () => {
  console.log(`Book API listening on http://localhost:${PORT}`);
});
```

### server/.gitignore
```
node_modules/
data.db
```

### client/package.json
```json
{
  "name": "book-client",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "scripts": {
    "dev": "vite",
    "build": "vite build",
    "preview": "vite preview"
  },
  "dependencies": {
    "react": "^18.3.1",
    "react-dom": "^18.3.1"
  },
  "devDependencies": {
    "@vitejs/plugin-react": "^4.3.1",
    "vite": "^5.4.0"
  }
}
```

### client/vite.config.js
```javascript
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

export default defineConfig({
  plugins: [react()],
  server: {
    proxy: {
      '/api': 'http://localhost:3001',
    },
  },
});
```

### client/index.html
```html
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>Books</title>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.jsx"></script>
  </body>
</html>
```

### client/src/main.jsx
```jsx
import React from 'react';
import ReactDOM from 'react-dom/client';
import App from './App.jsx';

ReactDOM.createRoot(document.getElementById('root')).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
```

### client/src/App.jsx
```jsx
import { useCallback, useEffect, useState } from 'react';

const emptyForm = { id: null, title: '', author: '', year: '', read: false };

export default function App() {
  const [books, setBooks] = useState([]);
  const [form, setForm] = useState(emptyForm);
  const [editing, setEditing] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try {
      setError('');
      const res = await fetch('/api/books');
      if (!res.ok) throw new Error(`Failed to load books (${res.status})`);
      const data = await res.json();
      setBooks(data);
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
      read: book.read,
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

    const url = editing ? `/api/books/${form.id}` : '/api/books';
    const method = editing ? 'PUT' : 'POST';

    try {
      const res = await fetch(url, {
        method,
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });

      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || `Request failed (${res.status})`);
      }

      setForm(emptyForm);
      setEditing(false);
      await load();
    } catch (e) {
      setError(e.message);
    }
  }

  async function toggleRead(book) {
    try {
      const res = await fetch(`/api/books/${book.id}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          title: book.title,
          author: book.author,
          year: book.year,
          read: !book.read,
        }),
      });
      if (!res.ok) throw new Error('Failed to update book');
      setBooks((prev) =>
        prev.map((b) => (b.id === book.id ? { ...b, read: !b.read } : b))
      );
    } catch (e) {
      setError(e.message);
    }
  }

  async function removeBook(book) {
    if (!window.confirm(`Delete "${book.title}"?`)) return;
    try {
      const res = await fetch(`/api/books/${book.id}`, { method: 'DELETE' });
      if (!res.ok) throw new Error('Failed to delete book');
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
        <h2>{editing ? 'Edit book' : 'Add book'}</h2>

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
                <tr key={book.id}>
                  <td>{book.id}</td>
                  <td>{book.title}</td>
                  <td>{book.author}</td>
                  <td>{book.year ?? ''}</td>
                  <td>
                    <input
                      type="checkbox"
                      checked={book.read}
                      onChange={() => toggleRead(book)}
                    />
                  </td>
                  <td>
                    <button type="button" onClick={() => startEdit(book)}>
                      Edit
                    </button>{' '}
                    <button
                      type="button"
                      className="danger"
                      onClick={() => removeBook(book)}
                    >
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

### client/.gitignore
```
node_modules/
dist/
```

### README.md
```markdown
# Books — Full-Stack CRUD

A small full-stack app that manages a single `books` table.

- **Backend:** Node.js + Express REST API, SQLite via the built-in `node:sqlite` module (file: `server/data.db`).
- **Frontend:** React + Vite. The dev server proxies `/api` to `http://localhost:3001`.

## Requirements

- Node.js (developed and tested on Node 26). The server uses the built-in `node:sqlite` module (no native compilation needed).

## Run the API

```bash
cd server
npm install
npm start
```

The API listens on `http://localhost:3001`. Set a different port with the `PORT` env var:

```bash
PORT=4000 npm start
```

## Run the UI

In a second terminal:

```bash
cd client
npm install
npm run dev
```

Open the URL Vite prints (usually `http://localhost:5173`). Requests to `/api/*` are proxied to the API on port 3001.

## Build the UI

```bash
cd client
npm run build
```

## API

| Method | Path              | Description                          |
| ------ | ----------------- | ------------------------------------ |
| GET    | /api/books        | List all books                       |
| GET    | /api/books/:id    | Get one book (404 if not found)      |
| POST   | /api/books        | Create a book                        |
| PUT    | /api/books/:id    | Update a book (404 if not found)     |
| DELETE | /api/books/:id    | Delete a book (404 if not found)     |

`title` and `author` are required; a missing/empty value on POST or PUT returns HTTP 400. `year` is optional; `read` is a boolean defaulting to `false`.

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
```

A couple of implementation notes:

- The server uses Node's built-in `node:sqlite` (`DatabaseSync`), so there are **no native build dependencies** — `npm install` only pulls Express, and `npm start` just runs `node index.js`.
- The `read` column is stored as `0`/`1` in SQLite and converted to a real boolean in every JSON response, so the client always receives `true`/`false`.
- Unknown or non-integer ids return 404/400 as specified, and the data file `server/data.db` is created automatically on first run.

Run the API and the client in two separate terminals (commands are in the README). If you hit any runtime error, paste the exact message and I'll fix it.