### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "description": "REST API for managing books stored in SQLite",
  "type": "module",
  "main": "server.js",
  "scripts": {
    "start": "node server.js"
  },
  "engines": {
    "node": ">=22.0.0"
  }
}
```

### server/server.js
```js
import http from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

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
    read: Boolean(row.read)
  };
}

function sendJson(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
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
      if (!data) {
        resolve({});
        return;
      }
      try {
        resolve(JSON.parse(data));
      } catch {
        reject(new Error('Invalid JSON'));
      }
    });
    req.on('error', reject);
  });
}

function parseYear(value) {
  // Returns { ok: true, value: null | integer } or { ok: false }
  if (value === undefined || value === null || value === '') {
    return { ok: true, value: null };
  }
  if (typeof value === 'number') {
    if (!Number.isInteger(value)) return { ok: false };
    return { ok: true, value };
  }
  if (typeof value === 'string') {
    const trimmed = value.trim();
    if (trimmed === '') return { ok: true, value: null };
    const parsed = Number(trimmed);
    if (!Number.isInteger(parsed)) return { ok: false };
    return { ok: true, value: parsed };
  }
  return { ok: false };
}

function validateTitleAuthor(body) {
  if (
    typeof body.title !== 'string' ||
    body.title.trim() === '' ||
    typeof body.author !== 'string' ||
    body.author.trim() === ''
  ) {
    return 'title and author are required and must not be empty';
  }
  return null;
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.method === 'OPTIONS') {
      res.writeHead(204, {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type'
      });
      res.end();
      return;
    }

    const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
    const parts = url.pathname.split('/').filter(Boolean);

    // Only handle /api/books and /api/books/:id
    if (parts[0] !== 'api' || parts[1] !== 'books' || parts.length > 3) {
      sendJson(res, 404, { error: 'Not found' });
      return;
    }

    const idPart = parts[2];
    let id = null;
    if (idPart !== undefined) {
      id = Number(idPart);
      if (!Number.isInteger(id)) {
        sendJson(res, 404, { error: 'Book not found' });
        return;
      }
    }

    if (req.method === 'GET' && id === null) {
      const rows = db.prepare('SELECT * FROM books ORDER BY id').all();
      sendJson(res, 200, rows.map(rowToBook));
      return;
    }

    if (req.method === 'GET' && id !== null) {
      const row = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      if (!row) {
        sendJson(res, 404, { error: 'Book not found' });
        return;
      }
      sendJson(res, 200, rowToBook(row));
      return;
    }

    if (req.method === 'POST' && id === null) {
      let body;
      try {
        body = await readBody(req);
      } catch {
        sendJson(res, 400, { error: 'Invalid JSON' });
        return;
      }
      const validationError = validateTitleAuthor(body);
      if (validationError) {
        sendJson(res, 400, { error: validationError });
        return;
      }
      const yearResult = parseYear(body.year);
      if (!yearResult.ok) {
        sendJson(res, 400, { error: 'year must be an integer' });
        return;
      }
      const read = body.read === undefined ? 0 : body.read ? 1 : 0;
      const result = db
        .prepare('INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)')
        .run(body.title.trim(), body.author.trim(), yearResult.value, read);
      const row = db.prepare('SELECT * FROM books WHERE id = ?').get(Number(result.lastInsertRowid));
      sendJson(res, 201, rowToBook(row));
      return;
    }

    if (req.method === 'PUT' && id !== null) {
      const existing = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      if (!existing) {
        sendJson(res, 404, { error: 'Book not found' });
        return;
      }
      let body;
      try {
        body = await readBody(req);
      } catch {
        sendJson(res, 400, { error: 'Invalid JSON' });
        return;
      }
      const validationError = validateTitleAuthor(body);
      if (validationError) {
        sendJson(res, 400, { error: validationError });
        return;
      }
      let yearValue;
      if (body.year === undefined) {
        yearValue = existing.year;
      } else {
        const yearResult = parseYear(body.year);
        if (!yearResult.ok) {
          sendJson(res, 400, { error: 'year must be an integer' });
          return;
        }
        yearValue = yearResult.value;
      }
      const readValue = body.read === undefined ? existing.read : body.read ? 1 : 0;
      db.prepare('UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?')
        .run(body.title.trim(), body.author.trim(), yearValue, readValue, id);
      const row = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      sendJson(res, 200, rowToBook(row));
      return;
    }

    if (req.method === 'DELETE' && id !== null) {
      const existing = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      if (!existing) {
        sendJson(res, 404, { error: 'Book not found' });
        return;
      }
      db.prepare('DELETE FROM books WHERE id = ?').run(id);
      sendJson(res, 200, { message: 'Book deleted', id });
      return;
    }

    sendJson(res, 404, { error: 'Not found' });
  } catch (err) {
    console.error(err);
    sendJson(res, 500, { error: 'Internal server error' });
  }
});

server.listen(PORT, '0.0.0.0', () => {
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
    port: 5173,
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
import { createRoot } from 'react-dom/client';
import App from './App.jsx';
import './index.css';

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
  const [loading, setLoading] = useState(true);

  async function loadBooks() {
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
      [name]: type === 'checkbox' ? checked : value
    }));
  }

  async function handleSubmit(e) {
    e.preventDefault();
    setError('');
    const payload = {
      title: form.title,
      author: form.author,
      year: form.year === '' ? null : Number(form.year),
      read: Boolean(form.read)
    };
    try {
      let res;
      if (editingId !== null) {
        res = await fetch(`/api/books/${editingId}`, {
          method: 'PUT',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload)
        });
      } else {
        res = await fetch('/api/books', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload)
        });
      }
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || 'Failed to save book');
      }
      setForm(emptyForm);
      setEditingId(null);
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
      read: Boolean(book.read)
    });
  }

  function cancelEdit() {
    setEditingId(null);
    setForm(emptyForm);
  }

  async function toggleRead(book) {
    try {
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
      if (!res.ok) throw new Error('Failed to update book');
      await loadBooks();
    } catch (err) {
      setError(err.message);
    }
  }

  async function deleteBook(id) {
    if (!window.confirm('Delete this book?')) return;
    try {
      const res = await fetch(`/api/books/${id}`, { method: 'DELETE' });
      if (!res.ok) throw new Error('Failed to delete book');
      if (editingId === id) cancelEdit();
      await loadBooks();
    } catch (err) {
      setError(err.message);
    }
  }

  return (
    <main>
      <h1>Books</h1>

      <form onSubmit={handleSubmit}>
        <h2>{editingId !== null ? 'Edit Book' : 'Add Book'}</h2>
        <div>
          <label htmlFor="title">Title</label>
          <input
            id="title"
            name="title"
            type="text"
            value={form.title}
            onChange={handleChange}
            required
          />
        </div>
        <div>
          <label htmlFor="author">Author</label>
          <input
            id="author"
            name="author"
            type="text"
            value={form.author}
            onChange={handleChange}
            required
          />
        </div>
        <div>
          <label htmlFor="year">Year</label>
          <input
            id="year"
            name="year"
            type="number"
            value={form.year}
            onChange={handleChange}
          />
        </div>
        <div>
          <label htmlFor="read">
            <input
              id="read"
              name="read"
              type="checkbox"
              checked={form.read}
              onChange={handleChange}
            />{' '}
            Read
          </label>
        </div>
        <button type="submit">{editingId !== null ? 'Update Book' : 'Add Book'}</button>
        {editingId !== null && (
          <button type="button" onClick={cancelEdit}>
            Cancel
          </button>
        )}
      </form>

      {error && <p className="error">{error}</p>}
      {loading ? (
        <p>Loading...</p>
      ) : books.length === 0 ? (
        <p>No books yet.</p>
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
            {books.map((book) => (
              <tr key={book.id}>
                <td>{book.id}</td>
                <td>{book.title}</td>
                <td>{book.author}</td>
                <td>{book.year ?? ''}</td>
                <td>{book.read ? 'Yes' : 'No'}</td>
                <td>
                  <button type="button" onClick={() => toggleRead(book)}>
                    {book.read ? 'Mark unread' : 'Mark read'}
                  </button>
                  <button type="button" onClick={() => startEdit(book)}>
                    Edit
                  </button>
                  <button type="button" onClick={() => deleteBook(book.id)}>
                    Delete
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </main>
  );
}
```

### client/src/index.css
```css
body {
  font-family: system-ui, sans-serif;
  margin: 2rem;
  color: #222;
}

main {
  max-width: 900px;
}

form {
  border: 1px solid #ccc;
  padding: 1rem;
  margin-bottom: 1.5rem;
  display: flex;
  flex-direction: column;
  gap: 0.75rem;
  max-width: 420px;
}

form h2 {
  margin: 0;
}

label {
  display: flex;
  flex-direction: column;
  gap: 0.25rem;
}

label:has(input[type='checkbox']) {
  flex-direction: row;
  align-items: center;
}

input {
  padding: 0.4rem;
}

button {
  padding: 0.4rem 0.8rem;
  cursor: pointer;
}

table {
  border-collapse: collapse;
  width: 100%;
}

th,
td {
  border: 1px solid #ccc;
  padding: 0.5rem;
  text-align: left;
}

td button {
  margin-right: 0.5rem;
}

.error {
  color: #b00020;
}
```

### README.md
```markdown
# Books CRUD App

A small full-stack CRUD web app for managing books. The backend is a Node.js REST API using SQLite, and the frontend is a React app built with Vite.

## Backend

```sh
cd server
npm install
npm start
```

The API listens on port `3001` by default. Set the `PORT` environment variable to use a different port:

```sh
PORT=4000 npm start
```

Data is stored in `server/data.db`.

## Frontend

```sh
cd client
npm install
npm run dev
```

The Vite dev server serves the UI (usually at http://localhost:5173) and proxies `/api` requests to `http://localhost:3001`.

To build the frontend for production:

```sh
cd client
npm run build
```

## API

- `GET /api/books` — list all books
- `GET /api/books/:id` — get one book
- `POST /api/books` — create a book
- `PUT /api/books/:id` — update a book
- `DELETE /api/books/:id` — delete a book
```
