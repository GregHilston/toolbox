### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "description": "REST API for managing books stored in SQLite",
  "type": "module",
  "main": "index.js",
  "scripts": {
    "start": "node index.js"
  },
  "dependencies": {}
}
```

### server/index.js
```js
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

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
  )
`);

function rowToBook(row) {
  if (!row) return null;
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    year: row.year ?? null,
    read: Boolean(row.read),
  };
}

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Content-Length': Buffer.byteLength(body),
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on('data', (chunk) => chunks.push(chunk));
    req.on('end', () => {
      const raw = Buffer.concat(chunks).toString('utf8').trim();
      if (!raw) {
        resolve({});
        return;
      }
      try {
        resolve(JSON.parse(raw));
      } catch {
        reject(new Error('Invalid JSON'));
      }
    });
    req.on('error', reject);
  });
}

function isNonEmptyString(value) {
  return typeof value === 'string' && value.trim().length > 0;
}

function parseYear(value) {
  if (value === undefined || value === null || value === '') {
    return { valid: true, value: null };
  }
  const num = Number(value);
  if (!Number.isInteger(num)) {
    return { valid: false, value: null };
  }
  return { valid: true, value: num };
}

function parseRead(value, fallback = false) {
  if (value === undefined || value === null) return fallback;
  if (typeof value === 'boolean') return value;
  if (typeof value === 'number') return value !== 0;
  if (typeof value === 'string') {
    if (value.toLowerCase() === 'true' || value === '1') return true;
    if (value.toLowerCase() === 'false' || value === '0') return false;
  }
  return Boolean(value);
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
    const pathname = url.pathname.replace(/\/+$/, '') || '/';

    // GET /api/books
    if (req.method === 'GET' && pathname === '/api/books') {
      const rows = db.prepare('SELECT * FROM books ORDER BY id ASC').all();
      sendJson(res, 200, rows.map(rowToBook));
      return;
    }

    // POST /api/books
    if (req.method === 'POST' && pathname === '/api/books') {
      let body;
      try {
        body = await readBody(req);
      } catch {
        sendJson(res, 400, { error: 'Invalid JSON' });
        return;
      }

      if (!isNonEmptyString(body.title) || !isNonEmptyString(body.author)) {
        sendJson(res, 400, { error: 'title and author are required' });
        return;
      }

      const year = parseYear(body.year);
      if (!year.valid) {
        sendJson(res, 400, { error: 'year must be an integer' });
        return;
      }

      const result = db
        .prepare('INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)')
        .run(body.title.trim(), body.author.trim(), year.value, parseRead(body.read, false) ? 1 : 0);

      const created = db.prepare('SELECT * FROM books WHERE id = ?').get(Number(result.lastInsertRowid));
      sendJson(res, 201, rowToBook(created));
      return;
    }

    const match = pathname.match(/^\/api\/books\/([^/]+)$/);
    if (match) {
      const id = Number(match[1]);

      if (!Number.isInteger(id) || id <= 0) {
        sendJson(res, 404, { error: 'Book not found' });
        return;
      }

      // GET /api/books/:id
      if (req.method === 'GET') {
        const row = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
        if (!row) {
          sendJson(res, 404, { error: 'Book not found' });
          return;
        }
        sendJson(res, 200, rowToBook(row));
        return;
      }

      // PUT /api/books/:id
      if (req.method === 'PUT') {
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

        if (!isNonEmptyString(body.title) || !isNonEmptyString(body.author)) {
          sendJson(res, 400, { error: 'title and author are required' });
          return;
        }

        const year = parseYear(body.year);
        if (!year.valid) {
          sendJson(res, 400, { error: 'year must be an integer' });
          return;
        }

        db.prepare('UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?').run(
          body.title.trim(),
          body.author.trim(),
          year.value,
          parseRead(body.read, Boolean(existing.read)) ? 1 : 0,
          id
        );

        const updated = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
        sendJson(res, 200, rowToBook(updated));
        return;
      }

      // DELETE /api/books/:id
      if (req.method === 'DELETE') {
        const existing = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
        if (!existing) {
          sendJson(res, 404, { error: 'Book not found' });
          return;
        }
        db.prepare('DELETE FROM books WHERE id = ?').run(id);
        sendJson(res, 200, { message: 'Book deleted' });
        return;
      }
    }

    sendJson(res, 404, { error: 'Not found' });
  } catch (err) {
    console.error(err);
    sendJson(res, 500, { error: 'Internal server error' });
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
    "react": "^18.3.1",
    "react-dom": "^18.3.1"
  },
  "devDependencies": {
    "@vitejs/plugin-react": "^4.3.4",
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

const emptyForm = {
  title: '',
  author: '',
  year: '',
  read: false,
};

export default function App() {
  const [books, setBooks] = useState([]);
  const [form, setForm] = useState(emptyForm);
  const [editingId, setEditingId] = useState(null);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);

  async function loadBooks() {
    try {
      const response = await fetch('/api/books');
      if (!response.ok) throw new Error('Failed to load books');
      const data = await response.json();
      setBooks(Array.isArray(data) ? data : []);
      setError('');
    } catch {
      setError('Failed to load books');
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadBooks();
  }, []);

  function handleChange(event) {
    const { name, value, type, checked } = event.target;
    setForm((previous) => ({
      ...previous,
      [name]: type === 'checkbox' ? checked : value,
    }));
  }

  function buildPayload() {
    const payload = {
      title: form.title.trim(),
      author: form.author.trim(),
      read: Boolean(form.read),
    };
    if (form.year !== '' && form.year !== null && form.year !== undefined) {
      const year = Number(form.year);
      if (Number.isInteger(year)) payload.year = year;
    }
    return payload;
  }

  async function handleSubmit(event) {
    event.preventDefault();
    setError('');

    const payload = buildPayload();

    if (!payload.title || !payload.author) {
      setError('Title and author are required');
      return;
    }

    const url = editingId ? `/api/books/${editingId}` : '/api/books';
    const method = editingId ? 'PUT' : 'POST';

    const response = await fetch(url, {
      method,
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    });

    if (!response.ok) {
      const data = await response.json().catch(() => ({}));
      setError(data.error || 'Failed to save book');
      return;
    }

    setForm(emptyForm);
    setEditingId(null);
    await loadBooks();
  }

  function handleEdit(book) {
    setEditingId(book.id);
    setForm({
      title: book.title || '',
      author: book.author || '',
      year: book.year ?? '',
      read: Boolean(book.read),
    });
    setError('');
  }

  function handleCancelEdit() {
    setEditingId(null);
    setForm(emptyForm);
  }

  async function handleToggleRead(book) {
    const response = await fetch(`/api/books/${book.id}`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        title: book.title,
        author: book.author,
        year: book.year ?? undefined,
        read: !book.read,
      }),
    });
    if (response.ok) {
      await loadBooks();
    } else {
      setError('Failed to update book');
    }
  }

  async function handleDelete(id) {
    const response = await fetch(`/api/books/${id}`, {
      method: 'DELETE',
    });
    if (response.ok) {
      if (editingId === id) {
        setEditingId(null);
        setForm(emptyForm);
      }
      await loadBooks();
    } else {
      setError('Failed to delete book');
    }
  }

  return (
    <main className="container">
      <h1>Books</h1>

      <form onSubmit={handleSubmit} className="book-form">
        <h2>{editingId ? 'Edit Book' : 'Add Book'}</h2>

        <label>
          Title
          <input
            data-testid="title-input"
            name="title"
            type="text"
            value={form.title}
            onChange={handleChange}
            placeholder="Title"
            required
          />
        </label>

        <label>
          Author
          <input
            data-testid="author-input"
            name="author"
            type="text"
            value={form.author}
            onChange={handleChange}
            placeholder="Author"
            required
          />
        </label>

        <label>
          Year
          <input
            data-testid="year-input"
            name="year"
            type="number"
            value={form.year}
            onChange={handleChange}
            placeholder="Year"
          />
        </label>

        <label className="checkbox-label">
          <input
            data-testid="read-input"
            name="read"
            type="checkbox"
            checked={form.read}
            onChange={handleChange}
          />
          Read
        </label>

        {error && <p className="error" role="alert">{error}</p>}

        <div className="form-actions">
          <button type="submit">{editingId ? 'Update Book' : 'Add Book'}</button>
          {editingId && (
            <button type="button" onClick={handleCancelEdit}>
              Cancel
            </button>
          )}
        </div>
      </form>

      {loading ? (
        <p>Loading...</p>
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
                  <button type="button" onClick={() => handleEdit(book)}>
                    Edit
                  </button>{' '}
                  <button type="button" onClick={() => handleToggleRead(book)}>
                    Toggle Read
                  </button>{' '}
                  <button type="button" onClick={() => handleDelete(book.id)}>
                    Delete
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      {!loading && books.length === 0 && <p>No books yet.</p>}
    </main>
  );
}
```

### client/src/index.css
```css
* {
  box-sizing: border-box;
}

body {
  margin: 0;
  font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
  background: #f5f5f5;
  color: #222;
}

.container {
  max-width: 900px;
  margin: 0 auto;
  padding: 24px;
}

.book-form {
  display: flex;
  flex-direction: column;
  gap: 12px;
  background: #fff;
  padding: 16px;
  border: 1px solid #ddd;
  border-radius: 8px;
  margin-bottom: 24px;
}

.book-form h2 {
  margin: 0;
}

.book-form label {
  display: flex;
  flex-direction: column;
  gap: 6px;
  font-weight: 600;
}

.book-form input[type="text"],
.book-form input[type="number"] {
  padding: 8px;
  border: 1px solid #ccc;
  border-radius: 4px;
}

.checkbox-label {
  flex-direction: row !important;
  align-items: center;
  gap: 8px !important;
}

.form-actions {
  display: flex;
  gap: 8px;
}

button {
  padding: 8px 12px;
  cursor: pointer;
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

th,
td {
  border: 1px solid #ddd;
  padding: 8px;
  text-align: left;
}

th {
  background: #eee;
}
```

### README.md
```markdown
# Books App

A small full-stack CRUD web app for managing books.

- Backend: Node.js REST API using the built-in SQLite support, storing data in `server/data.db`.
- Frontend: React app built with Vite. The dev server proxies `/api` to `http://localhost:3001`.

## Run the backend

```bash
cd server
npm install
npm start
```

The API listens on port `3001` by default, or on the port given by the `PORT` environment variable.

## Run the frontend

In a second terminal:

```bash
cd client
npm install
npm run dev
```

Open the URL printed by Vite (usually http://localhost:5173).

## Build the frontend

```bash
cd client
npm run build
```
```