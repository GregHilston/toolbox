### server/package.json
```json
{
  "name": "book-api",
  "version": "1.0.0",
  "private": true,
  "description": "Minimal Node.js + node:sqlite REST API for managing books.",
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
'use strict';

const http = require('node:http');
const path = require('node:path');
const { DatabaseSync } = require('node:sqlite');

const PORT = Number(process.env.PORT) || 3001;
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

const stmtInsert = db.prepare(
  'INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)'
);
const stmtGetById = db.prepare('SELECT * FROM books WHERE id = ?');
const stmtGetAll = db.prepare('SELECT * FROM books ORDER BY id');
const stmtUpdate = db.prepare(
  'UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?'
);
const stmtDelete = db.prepare('DELETE FROM books WHERE id = ?');

function rowToBook(row) {
  if (!row) return null;
  return {
    id: Number(row.id),
    title: row.title,
    author: row.author,
    year: row.year === null || row.year === undefined ? null : Number(row.year),
    read: Boolean(row.read),
  };
}

function parseId(raw) {
  if (!/^\d+$/.test(raw)) return null;
  const n = Number(raw);
  return Number.isInteger(n) ? n : null;
}

function sendJson(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
    });
    req.on('end', () => {
      if (!data) return resolve({});
      try {
        resolve(JSON.parse(data));
      } catch {
        reject(new SyntaxError('Invalid JSON body'));
      }
    });
    req.on('error', reject);
  });
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
    const pathname = url.pathname;
    const method = req.method;

    if (pathname === '/api/books') {
      if (method === 'GET') {
        const rows = stmtGetAll.all();
        return sendJson(res, 200, rows.map(rowToBook));
      }
      if (method === 'POST') {
        const body = await readBody(req);
        const title = body.title;
        const author = body.author;
        if (
          title === undefined ||
          title === null ||
          String(title).trim() === '' ||
          author === undefined ||
          author === null ||
          String(author).trim() === ''
        ) {
          return sendJson(res, 400, { error: 'title and author are required' });
        }
        const year =
          body.year === null || body.year === undefined || body.year === ''
            ? null
            : Number(body.year);
        const read = body.read ? 1 : 0;
        const info = stmtInsert.run([
          String(title).trim(),
          String(author).trim(),
          year,
          read,
        ]);
        const row = stmtGetById.get([Number(info.lastInsertRowid)]);
        return sendJson(res, 201, rowToBook(row));
      }
      return sendJson(res, 405, { error: 'Method not allowed' });
    }

    const itemMatch = pathname.match(/^\/api\/books\/([^/]+)$/);
    if (itemMatch) {
      const id = parseId(itemMatch[1]);
      if (id === null) {
        return sendJson(res, 400, { error: 'Invalid id' });
      }
      const existing = stmtGetById.get([id]);
      if (!existing) {
        return sendJson(res, 404, { error: 'Book not found' });
      }
      if (method === 'GET') {
        return sendJson(res, 200, rowToBook(existing));
      }
      if (method === 'PUT') {
        const body = await readBody(req);
        const title = body.title;
        const author = body.author;
        if (
          title === undefined ||
          title === null ||
          String(title).trim() === '' ||
          author === undefined ||
          author === null ||
          String(author).trim() === ''
        ) {
          return sendJson(res, 400, { error: 'title and author are required' });
        }
        const year =
          body.year === null || body.year === undefined || body.year === ''
            ? null
            : Number(body.year);
        const read = body.read ? 1 : 0;
        stmtUpdate.run([String(title).trim(), String(author).trim(), year, read, id]);
        const row = stmtGetById.get([id]);
        return sendJson(res, 200, rowToBook(row));
      }
      if (method === 'DELETE') {
        stmtDelete.run([id]);
        return sendJson(res, 200, { success: true, id });
      }
      return sendJson(res, 405, { error: 'Method not allowed' });
    }

    return sendJson(res, 404, { error: 'Not found' });
  } catch (err) {
    if (err instanceof SyntaxError) {
      return sendJson(res, 400, { error: 'Invalid JSON body' });
    }
    return sendJson(res, 500, { error: 'Internal server error' });
  }
});

server.listen(PORT, () => {
  console.log(`Book API listening on http://localhost:${PORT}`);
});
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
    "@vitejs/plugin-react": "^4.3.4",
    "vite": "^5.4.10"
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
import './styles.css';

ReactDOM.createRoot(document.getElementById('root')).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
```

### client/src/App.jsx
```jsx
import { useEffect, useState } from 'react';

const EMPTY = { title: '', author: '', year: '', read: false };

async function parseOrThrow(res) {
  if (res.ok) return res.json();
  let message = `Request failed (${res.status})`;
  try {
    const data = await res.json();
    if (data && data.error) message = data.error;
  } catch {
    /* ignore */
  }
  throw new Error(message);
}

export default function App() {
  const [books, setBooks] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [form, setForm] = useState(EMPTY);
  const [editingId, setEditingId] = useState(null);
  const [saving, setSaving] = useState(false);

  async function loadBooks() {
    try {
      setError('');
      const res = await fetch('/api/books');
      const data = await parseOrThrow(res);
      setBooks(data);
    } catch (e) {
      setError(e.message);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadBooks();
  }, []);

  function handleChange(e) {
    const { name, value, type, checked } = e.target;
    setForm((f) => ({ ...f, [name]: type === 'checkbox' ? checked : value }));
  }

  function resetForm() {
    setForm(EMPTY);
    setEditingId(null);
  }

  function startEdit(book) {
    setEditingId(book.id);
    setForm({
      title: book.title,
      author: book.author,
      year: book.year === null || book.year === undefined ? '' : String(book.year),
      read: Boolean(book.read),
    });
  }

  async function handleSubmit(e) {
    e.preventDefault();
    if (!form.title.trim() || !form.author.trim()) {
      setError('Title and author are required.');
      return;
    }
    setSaving(true);
    setError('');
    const payload = {
      title: form.title.trim(),
      author: form.author.trim(),
      year: form.year === '' ? null : Number(form.year),
      read: Boolean(form.read),
    };
    try {
      let res;
      if (editingId === null) {
        res = await fetch('/api/books', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload),
        });
      } else {
        res = await fetch(`/api/books/${editingId}`, {
          method: 'PUT',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload),
        });
      }
      const saved = await parseOrThrow(res);
      if (editingId === null) {
        setBooks((b) => [...b, saved]);
      } else {
        setBooks((b) => b.map((x) => (x.id === saved.id ? saved : x)));
      }
      resetForm();
    } catch (err) {
      setError(err.message);
    } finally {
      setSaving(false);
    }
  }

  async function toggleRead(book) {
    setError('');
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
      const saved = await parseOrThrow(res);
      setBooks((b) => b.map((x) => (x.id === saved.id ? saved : x)));
    } catch (err) {
      setError(err.message);
    }
  }

  async function handleDelete(id) {
    if (!window.confirm('Delete this book?')) return;
    setError('');
    try {
      const res = await fetch(`/api/books/${id}`, { method: 'DELETE' });
      await parseOrThrow(res);
      setBooks((b) => b.filter((x) => x.id !== id));
      if (editingId === id) resetForm();
    } catch (err) {
      setError(err.message);
    }
  }

  return (
    <div className="container">
      <h1>Books</h1>

      <form className="book-form" onSubmit={handleSubmit}>
        <h2>{editingId === null ? 'Add a book' : `Edit book #${editingId}`}</h2>
        <label>
          Title
          <input
            name="title"
            value={form.title}
            onChange={handleChange}
            placeholder="Title"
          />
        </label>
        <label>
          Author
          <input
            name="author"
            value={form.author}
            onChange={handleChange}
            placeholder="Author"
          />
        </label>
        <label>
          Year
          <input
            name="year"
            type="number"
            value={form.year}
            onChange={handleChange}
            placeholder="Year"
          />
        </label>
        <label className="checkbox">
          <input
            name="read"
            type="checkbox"
            checked={form.read}
            onChange={handleChange}
          />
          Read
        </label>
        <div className="form-actions">
          <button type="submit" disabled={saving}>
            {editingId === null ? 'Add book' : 'Save changes'}
          </button>
          {editingId !== null && (
            <button type="button" onClick={resetForm}>
              Cancel
            </button>
          )}
        </div>
      </form>

      {error && <div className="error">{error}</div>}

      {loading ? (
        <p>Loading books…</p>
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
                  <td>{book.year === null || book.year === undefined ? '' : book.year}</td>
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
                    <button type="button" onClick={() => handleDelete(book.id)}>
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

### client/src/styles.css
```css
* {
  box-sizing: border-box;
}

body {
  margin: 0;
  font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif;
  background: #f5f6f8;
  color: #1f2933;
}

.container {
  max-width: 860px;
  margin: 0 auto;
  padding: 2rem 1rem 4rem;
}

h1 {
  margin: 0 0 1.5rem;
}

.book-form {
  background: #fff;
  border: 1px solid #e1e4e8;
  border-radius: 8px;
  padding: 1rem 1.25rem;
  margin-bottom: 1.5rem;
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 0.75rem 1rem;
}

.book-form h2 {
  grid-column: 1 / -1;
  margin: 0 0 0.25rem;
  font-size: 1.1rem;
}

.book-form label {
  display: flex;
  flex-direction: column;
  font-size: 0.85rem;
  gap: 0.25rem;
}

.book-form input[type='text'],
.book-form input[type='number'],
.book-form input:not([type]) {
  padding: 0.4rem 0.5rem;
  border: 1px solid #cbd2d9;
  border-radius: 6px;
  font-size: 0.95rem;
}

.book-form .checkbox {
  flex-direction: row;
  align-items: center;
  gap: 0.5rem;
  font-size: 0.95rem;
}

.form-actions {
  grid-column: 1 / -1;
  display: flex;
  gap: 0.5rem;
}

button {
  padding: 0.4rem 0.8rem;
  border: 1px solid #cbd2d9;
  border-radius: 6px;
  background: #fff;
  cursor: pointer;
  font-size: 0.9rem;
}

button:hover {
  background: #f0f2f5;
}

button[type='submit'] {
  background: #2563eb;
  border-color: #2563eb;
  color: #fff;
}

button[type='submit']:hover {
  background: #1d4ed8;
}

table {
  width: 100%;
  border-collapse: collapse;
  background: #fff;
  border: 1px solid #e1e4e8;
  border-radius: 8px;
  overflow: hidden;
}

th,
td {
  text-align: left;
  padding: 0.6rem 0.75rem;
  border-bottom: 1px solid #eef0f2;
  font-size: 0.95rem;
}

th {
  background: #f0f2f5;
  font-weight: 600;
}

tr:last-child td {
  border-bottom: none;
}

.empty {
  text-align: center;
  color: #7b8794;
}

.error {
  background: #fdecea;
  color: #b71c1c;
  border: 1px solid #f5c2c0;
  border-radius: 6px;
  padding: 0.6rem 0.8rem;
  margin-bottom: 1rem;
  font-size: 0.9rem;
}
```

### client/.gitignore
```
node_modules
dist
```

### README.md
```markdown
# Books CRUD App

A small full-stack app that manages a single `books` table.

- **Backend:** Node.js REST API using the built-in `node:sqlite` module (no native dependencies). Data is stored in `server/data.db`.
- **Frontend:** React app built with Vite. The dev server proxies `/api` to the backend.

## Requirements

- Node.js 26 (or any version >= 22.5 that includes the built-in `node:sqlite` module).

## Run the backend

```bash
cd server
npm install
npm start
```

The API starts on **http://localhost:3001** by default. Set a different port with the `PORT` environment variable, e.g. `PORT=4000 npm start`.

### API endpoints

| Method | Path             | Description                          |
| ------ | ---------------- | ------------------------------------ |
| GET    | /api/books       | List all books                       |
| GET    | /api/books/:id   | Get one book                         |
| POST   | /api/books       | Create a book (title, author required) |
| PUT    | /api/books/:id   | Update a book (title, author required) |
| DELETE | /api/books/:id   | Delete a book                        |

POST/PUT with a missing or empty `title` or `author` returns `400`. An unknown id returns `404`.

## Run the frontend

In a second terminal:

```bash
cd client
npm install
npm run dev
```

Open the URL shown by Vite (default **http://localhost:5173**). The Vite dev server proxies `/api` requests to `http://localhost:3001`.

To build for production:

```bash
npm run build
```

## Project structure

```
.
├── server/
│   ├── package.json
│   └── server.js        # REST API + SQLite storage (data.db created at runtime)
├── client/
│   ├── package.json
│   ├── vite.config.js
│   ├── index.html
│   └── src/
│       ├── main.jsx
│       ├── App.jsx
│       └── styles.css
└── README.md
```
```