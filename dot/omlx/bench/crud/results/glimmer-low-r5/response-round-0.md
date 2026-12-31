### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "description": "REST API for managing books stored in SQLite",
  "type": "commonjs",
  "main": "server.js",
  "scripts": {
    "start": "node server.js"
  },
  "engines": {
    "node": ">=22"
  },
  "license": "ISC"
}
```

### server/server.js
```js
const http = require('http');
const fs = require('fs');
const path = require('path');
const { DatabaseSync } = require('node:sqlite');

const PORT = process.env.PORT ? Number(process.env.PORT) : 3001;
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

function rowToBook(row) {
  if (!row) return null;
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    year: row.year === null || row.year === undefined ? null : row.year,
    read: row.read === 1 || row.read === true
  };
}

function sendJson(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET,POST,PUT,DELETE,OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type'
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 1e6) {
        reject(new Error('Request body too large'));
        req.destroy();
      }
    });
    req.on('end', () => {
      if (!data) return resolve({});
      try {
        resolve(JSON.parse(data));
      } catch (e) {
        reject(e);
      }
    });
    req.on('error', reject);
  });
}

function isMissingOrEmpty(value) {
  return value === undefined || value === null || (typeof value === 'string' && value.trim() === '');
}

function parseYear(value) {
  if (value === undefined || value === null || value === '') return null;
  const year = Number(value);
  if (!Number.isInteger(year)) return null;
  return year;
}

function parseRead(value) {
  if (value === undefined || value === null) return false;
  if (typeof value === 'boolean') return value;
  if (typeof value === 'number') return value === 1;
  if (typeof value === 'string') {
    const lower = value.trim().toLowerCase();
    if (lower === 'true' || lower === '1') return true;
    if (lower === 'false' || lower === '0' || lower === '') return false;
  }
  return Boolean(value);
}

function validateBook(body) {
  if (isMissingOrEmpty(body.title) || isMissingOrEmpty(body.author)) {
    return 'title and author are required';
  }
  return null;
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.method === 'OPTIONS') {
      res.writeHead(204, {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET,POST,PUT,DELETE,OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type'
      });
      return res.end();
    }

    const url = new URL(req.url, `http://${req.headers.host}`);
    const parts = url.pathname.split('/').filter(Boolean);
    // Expect ["api", "books"] or ["api", "books", ":id"]

    if (parts[0] !== 'api' || parts[1] !== 'books' || parts.length > 3) {
      return sendJson(res, 404, { error: 'Not found' });
    }

    // GET /api/books
    if (req.method === 'GET' && parts.length === 2) {
      const rows = db.prepare('SELECT id, title, author, year, read FROM books ORDER BY id ASC').all();
      return sendJson(res, 200, rows.map(rowToBook));
    }

    // POST /api/books
    if (req.method === 'POST' && parts.length === 2) {
      let body;
      try {
        body = await readBody(req);
      } catch (e) {
        return sendJson(res, 400, { error: 'Invalid JSON body' });
      }
      const error = validateBook(body);
      if (error) return sendJson(res, 400, { error });

      const info = db.prepare(
        'INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)'
      ).run(
        String(body.title).trim(),
        String(body.author).trim(),
        parseYear(body.year),
        parseRead(body.read) ? 1 : 0
      );
      const created = db.prepare('SELECT id, title, author, year, read FROM books WHERE id = ?').get(Number(info.lastInsertRowid));
      return sendJson(res, 201, rowToBook(created));
    }

    // Operations on a specific book
    if (parts.length === 3) {
      const id = Number(parts[2]);
      if (!Number.isInteger(id)) {
        return sendJson(res, 404, { error: 'Book not found' });
      }

      // GET /api/books/:id
      if (req.method === 'GET') {
        const row = db.prepare('SELECT id, title, author, year, read FROM books WHERE id = ?').get(id);
        if (!row) return sendJson(res, 404, { error: 'Book not found' });
        return sendJson(res, 200, rowToBook(row));
      }

      // PUT /api/books/:id
      if (req.method === 'PUT') {
        let body;
        try {
          body = await readBody(req);
        } catch (e) {
          return sendJson(res, 400, { error: 'Invalid JSON body' });
        }
        const existing = db.prepare('SELECT id, title, author, year, read FROM books WHERE id = ?').get(id);
        if (!existing) return sendJson(res, 404, { error: 'Book not found' });

        const error = validateBook(body);
        if (error) return sendJson(res, 400, { error });

        db.prepare(
          'UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?'
        ).run(
          String(body.title).trim(),
          String(body.author).trim(),
          parseYear(body.year),
          parseRead(body.read) ? 1 : 0,
          id
        );
        const updated = db.prepare('SELECT id, title, author, year, read FROM books WHERE id = ?').get(id);
        return sendJson(res, 200, rowToBook(updated));
      }

      // DELETE /api/books/:id
      if (req.method === 'DELETE') {
        const existing = db.prepare('SELECT id FROM books WHERE id = ?').get(id);
        if (!existing) return sendJson(res, 404, { error: 'Book not found' });
        db.prepare('DELETE FROM books WHERE id = ?').run(id);
        return sendJson(res, 200, { message: 'Book deleted' });
      }
    }

    return sendJson(res, 404, { error: 'Not found' });
  } catch (err) {
    console.error(err);
    return sendJson(res, 500, { error: 'Internal server error' });
  }
});

server.listen(PORT, () => {
  console.log(`Server listening on port ${PORT}`);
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
    "vite": "^6.3.5"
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
    proxy: {
      '/api': 'http://localhost:3001'
    }
  }
});
```

### client/index.html
```html
<!DOCTYPE html>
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
import './index.css';

ReactDOM.createRoot(document.getElementById('root')).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
```

### client/src/App.jsx
```jsx
import { useEffect, useState } from 'react';

const emptyForm = { title: '', author: '', year: '', read: false };

export default function App() {
  const [books, setBooks] = useState([]);
  const [form, setForm] = useState(emptyForm);
  const [editingId, setEditingId] = useState(null);
  const [error, setError] = useState('');

  async function fetchBooks() {
    try {
      const res = await fetch('/api/books');
      if (!res.ok) throw new Error('Failed to fetch books');
      const data = await res.json();
      setBooks(Array.isArray(data) ? data : []);
    } catch (err) {
      setError(err.message);
    }
  }

  useEffect(() => {
    fetchBooks();
  }, []);

  function handleChange(e) {
    const { name, value, type, checked } = e.target;
    setForm((prev) => ({
      ...prev,
      [name]: type === 'checkbox' ? checked : value
    }));
  }

  async function handleSubmit(e) {
    e.preventDefault();
    setError('');
    const payload = {
      title: form.title.trim(),
      author: form.author.trim(),
      year: form.year === '' ? null : Number(form.year),
      read: Boolean(form.read)
    };

    const url = editingId ? `/api/books/${editingId}` : '/api/books';
    const method = editingId ? 'PUT' : 'POST';

    const res = await fetch(url, {
      method,
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload)
    });

    if (!res.ok) {
      const data = await res.json().catch(() => ({}));
      setError(data.error || 'Failed to save book');
      return;
    }

    setForm(emptyForm);
    setEditingId(null);
    await fetchBooks();
  }

  function startEdit(book) {
    setEditingId(book.id);
    setForm({
      title: book.title || '',
      author: book.author || '',
      year: book.year === null || book.year === undefined ? '' : String(book.year),
      read: Boolean(book.read)
    });
  }

  function cancelEdit() {
    setEditingId(null);
    setForm(emptyForm);
  }

  async function toggleRead(book) {
    const res = await fetch(`/api/books/${book.id}`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        title: book.title,
        author: book.author,
        year: book.year ?? null,
        read: !book.read
      })
    });
    if (res.ok) await fetchBooks();
  }

  async function handleDelete(id) {
    if (!window.confirm('Delete this book?')) return;
    const res = await fetch(`/api/books/${id}`, { method: 'DELETE' });
    if (res.ok) {
      if (editingId === id) {
        setEditingId(null);
        setForm(emptyForm);
      }
      await fetchBooks();
    }
  }

  return (
    <main className="container">
      <h1>Books</h1>

      <form onSubmit={handleSubmit} className="form">
        <h2>{editingId ? 'Edit Book' : 'Add Book'}</h2>
        {error && <p className="error">{error}</p>}
        <label>
          Title
          <input name="title" value={form.title} onChange={handleChange} required />
        </label>
        <label>
          Author
          <input name="author" value={form.author} onChange={handleChange} required />
        </label>
        <label>
          Year
          <input name="year" type="number" value={form.year} onChange={handleChange} />
        </label>
        <label className="checkbox">
          <input name="read" type="checkbox" checked={form.read} onChange={handleChange} />
          Read
        </label>
        <div className="actions">
          <button type="submit">{editingId ? 'Save' : 'Create'}</button>
          {editingId && (
            <button type="button" onClick={cancelEdit}>Cancel</button>
          )}
        </div>
      </form>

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
          {books.map((book) => (
            <tr key={book.id}>
              <td>{book.id}</td>
              <td>{book.title}</td>
              <td>{book.author}</td>
              <td>{book.year ?? ''}</td>
              <td>
                <input
                  type="checkbox"
                  checked={Boolean(book.read)}
                  onChange={() => toggleRead(book)}
                  aria-label={`Toggle read for ${book.title}`}
                />
              </td>
              <td>
                <button onClick={() => startEdit(book)}>Edit</button>{' '}
                <button onClick={() => handleDelete(book.id)}>Delete</button>
              </td>
            </tr>
          ))}
          {books.length === 0 && (
            <tr>
              <td colSpan="6">No books yet.</td>
            </tr>
          )}
        </tbody>
      </table>
    </main>
  );
}
```

### client/src/index.css
```css
body {
  font-family: system-ui, -apple-system, sans-serif;
  margin: 0;
  background: #f7f7f7;
  color: #222;
}

.container {
  max-width: 900px;
  margin: 0 auto;
  padding: 24px;
}

.form {
  background: #fff;
  padding: 16px;
  border: 1px solid #ddd;
  border-radius: 8px;
  display: grid;
  gap: 12px;
  margin-bottom: 24px;
}

.form label {
  display: grid;
  gap: 4px;
}

.form label.checkbox {
  display: flex;
  align-items: center;
  gap: 8px;
}

input {
  padding: 8px;
  border: 1px solid #ccc;
  border-radius: 4px;
}

button {
  padding: 8px 12px;
  cursor: pointer;
}

.actions {
  display: flex;
  gap: 8px;
}

.error {
  color: #b00020;
  margin: 0;
}

table {
  width: 100%;
  border-collapse: collapse;
  background: #fff;
}

th, td {
  border: 1px solid #ddd;
  padding: 8px;
  text-align: left;
}
```

### README.md
```markdown
# Books CRUD App

A small full-stack CRUD web app for managing a `books` table.

## Backend

```bash
cd server
npm install
npm start
```

The API listens on port `3001` by default, or on the port set in the `PORT` environment variable. Data is stored in SQLite at `server/data.db`.

Endpoints:

- `GET /api/books`
- `GET /api/books/:id`
- `POST /api/books`
- `PUT /api/books/:id`
- `DELETE /api/books/:id`

## Frontend

```bash
cd client
npm install
npm run dev
```

The Vite dev server proxies `/api` requests to `http://localhost:3001`.

To build for production:

```bash
npm run build
```
```