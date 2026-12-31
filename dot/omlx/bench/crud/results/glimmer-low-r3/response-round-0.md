### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "description": "REST API for books using Node.js and SQLite",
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
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = Number(process.env.PORT) || 3001;

const dbPath = path.join(__dirname, 'data.db');
const db = new DatabaseSync(dbPath);

db.exec(`
  CREATE TABLE IF NOT EXISTS books (
    id INTEGER PRIMARY KEY,
    title TEXT NOT NULL,
    author TEXT NOT NULL,
    year INTEGER,
    read INTEGER NOT NULL DEFAULT 0
  )
`);

function rowToBook(row) {
  if (!row) return null;
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    year: row.year === null || row.year === undefined ? null : row.year,
    read: Boolean(row.read),
  };
}

function sendJson(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 1e6) {
        reject(new Error('Payload too large'));
        req.destroy();
      }
    });
    req.on('end', () => {
      if (!data) return resolve({});
      try {
        resolve(JSON.parse(data));
      } catch {
        resolve(null);
      }
    });
    req.on('error', reject);
  });
}

function isMissingOrEmpty(value) {
  return typeof value !== 'string' || value.trim() === '';
}

function normalizeYear(value) {
  if (value === null || value === undefined || value === '') return null;
  const num = Number(value);
  return Number.isInteger(num) ? num : null;
}

function normalizeRead(value) {
  if (typeof value === 'boolean') return value ? 1 : 0;
  if (value === 1 || value === '1' || value === 'true') return 1;
  if (value === 0 || value === '0' || value === 'false') return 0;
  return null; // invalid / unspecified marker handled by callers
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.method === 'OPTIONS') {
      res.writeHead(204, {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type',
      });
      return res.end();
    }

    const url = new URL(req.url, `http://${req.headers.host}`);
    const parts = url.pathname.split('/').filter(Boolean); // e.g. ['api','books'] or ['api','books','1']

    if (parts[0] !== 'api' || parts[1] !== 'books' || parts.length > 3) {
      return sendJson(res, 404, { error: 'Not found' });
    }

    const idParam = parts[2];
    const id = idParam !== undefined ? Number(idParam) : null;
    if (idParam !== undefined && (!Number.isInteger(id) || id <= 0)) {
      return sendJson(res, 404, { error: 'Book not found' });
    }

    // GET /api/books
    if (req.method === 'GET' && idParam === undefined) {
      const rows = db.prepare('SELECT * FROM books ORDER BY id').all();
      return sendJson(res, 200, rows.map(rowToBook));
    }

    // GET /api/books/:id
    if (req.method === 'GET' && idParam !== undefined) {
      const row = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      if (!row) return sendJson(res, 404, { error: 'Book not found' });
      return sendJson(res, 200, rowToBook(row));
    }

    // POST /api/books
    if (req.method === 'POST' && idParam === undefined) {
      const body = await readBody(req);
      if (body === null) return sendJson(res, 400, { error: 'Invalid JSON' });
      if (isMissingOrEmpty(body.title) || isMissingOrEmpty(body.author)) {
        return sendJson(res, 400, { error: 'title and author are required' });
      }
      let readValue = 0;
      if (body.read !== undefined) {
        const normalized = normalizeRead(body.read);
        if (normalized === null) return sendJson(res, 400, { error: 'read must be a boolean' });
        readValue = normalized;
      }
      const result = db.prepare(
        'INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)'
      ).run(body.title.trim(), body.author.trim(), normalizeYear(body.year), readValue);
      const row = db.prepare('SELECT * FROM books WHERE id = ?').get(Number(result.lastInsertRowid));
      return sendJson(res, 201, rowToBook(row));
    }

    // PUT /api/books/:id
    if (req.method === 'PUT' && idParam !== undefined) {
      const existing = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      if (!existing) return sendJson(res, 404, { error: 'Book not found' });

      const body = await readBody(req);
      if (body === null) return sendJson(res, 400, { error: 'Invalid JSON' });
      if (isMissingOrEmpty(body.title) || isMissingOrEmpty(body.author)) {
        return sendJson(res, 400, { error: 'title and author are required' });
      }
      let readValue = existing.read;
      if (body.read !== undefined) {
        const normalized = normalizeRead(body.read);
        if (normalized === null) return sendJson(res, 400, { error: 'read must be a boolean' });
        readValue = normalized;
      }
      const yearValue = body.year !== undefined ? normalizeYear(body.year) : existing.year;
      db.prepare(
        'UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?'
      ).run(body.title.trim(), body.author.trim(), yearValue, readValue, id);
      const row = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      return sendJson(res, 200, rowToBook(row));
    }

    // DELETE /api/books/:id
    if (req.method === 'DELETE' && idParam !== undefined) {
      const existing = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      if (!existing) return sendJson(res, 404, { error: 'Book not found' });
      db.prepare('DELETE FROM books WHERE id = ?').run(id);
      return sendJson(res, 200, { message: 'Book deleted', id });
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
    "react": "^19.0.0",
    "react-dom": "^19.0.0"
  },
  "devDependencies": {
    "@vitejs/plugin-react": "^4.3.4",
    "vite": "^6.0.0"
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
import { createRoot } from 'react-dom/client';
import App from './App.jsx';
import './App.css';

createRoot(document.getElementById('root')).render(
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
  const [loading, setLoading] = useState(false);

  async function loadBooks() {
    setLoading(true);
    try {
      const res = await fetch('/api/books');
      if (!res.ok) throw new Error('Failed to load books');
      setBooks(await res.json());
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadBooks();
  }, []);

  function handleChange(e) {
    const { name, value, type, checked } = e.target;
    setForm((prev) => ({
      ...prev,
      [name]: type === 'checkbox' ? checked : value,
    }));
  }

  function resetForm() {
    setForm(emptyForm);
    setEditingId(null);
    setError('');
  }

  async function handleSubmit(e) {
    e.preventDefault();
    setError('');
    const payload = {
      title: form.title.trim(),
      author: form.author.trim(),
      year: form.year === '' ? null : Number(form.year),
      read: Boolean(form.read),
    };
    if (!payload.title || !payload.author) {
      setError('Title and author are required.');
      return;
    }
    try {
      const res = editingId
        ? await fetch(`/api/books/${editingId}`, {
            method: 'PUT',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(payload),
          })
        : await fetch('/api/books', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(payload),
          });
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || 'Request failed');
      }
      resetForm();
      await loadBooks();
    } catch (err) {
      setError(err.message);
    }
  }

  function startEdit(book) {
    setEditingId(book.id);
    setForm({
      title: book.title,
      author: book.author,
      year: book.year === null || book.year === undefined ? '' : String(book.year),
      read: Boolean(book.read),
    });
    setError('');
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
      await loadBooks();
    } catch (err) {
      setError(err.message);
    }
  }

  async function handleDelete(id) {
    if (!window.confirm('Delete this book?')) return;
    try {
      const res = await fetch(`/api/books/${id}`, { method: 'DELETE' });
      if (!res.ok) throw new Error('Failed to delete book');
      if (editingId === id) resetForm();
      await loadBooks();
    } catch (err) {
      setError(err.message);
    }
  }

  return (
    <main>
      <h1>Books</h1>
      {error && <p className="error">{error}</p>}

      <form onSubmit={handleSubmit}>
        <h2>{editingId ? 'Edit Book' : 'Add Book'}</h2>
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
        <button type="submit">{editingId ? 'Update Book' : 'Add Book'}</button>
        {editingId && (
          <button type="button" onClick={resetForm}>Cancel</button>
        )}
      </form>

      {loading && <p>Loading...</p>}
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
                <button type="button" onClick={() => startEdit(book)}>Edit</button>{' '}
                <button type="button" onClick={() => handleDelete(book.id)}>Delete</button>
              </td>
            </tr>
          ))}
          {books.length === 0 && !loading && (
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

### client/src/App.css
```css
main {
  font-family: system-ui, sans-serif;
  max-width: 900px;
  margin: 2rem auto;
  padding: 0 1rem;
}

form {
  display: flex;
  flex-wrap: wrap;
  gap: 1rem;
  align-items: end;
  border: 1px solid #ccc;
  padding: 1rem;
  margin-bottom: 1.5rem;
}

form h2 {
  width: 100%;
  margin: 0;
}

label {
  display: flex;
  flex-direction: column;
  gap: 0.25rem;
}

label.checkbox {
  flex-direction: row;
  align-items: center;
}

table {
  border-collapse: collapse;
  width: 100%;
}

th, td {
  border: 1px solid #ccc;
  padding: 0.5rem;
  text-align: left;
}

.error {
  color: red;
}
```

### README.md
```md
# Books CRUD App

A small full-stack CRUD app managing a `books` table (id, title, author, year, read).

## Backend

```bash
cd server
npm install
npm start
```

The API listens on the `PORT` environment variable (default `3001`) and stores data in `server/data.db`.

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

The Vite dev server proxies `/api` to `http://localhost:3001`. To build for production:

```bash
npm run build
```
```