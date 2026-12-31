### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "type": "module",
  "main": "index.js",
  "scripts": {
    "start": "node index.js"
  }
}
```

### server/index.js
```js
import { createServer } from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import { mkdirSync } from 'node:fs';
import { dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const PORT = Number(process.env.PORT) || 3001;
const DB_PATH = process.env.DB_PATH || `${__dirname}/data.db`;

mkdirSync(dirname(DB_PATH), { recursive: true });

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
    year: row.year === null || row.year === undefined ? null : row.year,
    read: Boolean(row.read),
  };
}

function sendJson(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, { 'Content-Type': 'application/json' });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', chunk => { data += chunk; });
    req.on('end', () => {
      if (!data) return resolve({});
      try {
        resolve(JSON.parse(data));
      } catch {
        reject(new Error('Invalid JSON'));
      }
    });
    req.on('error', reject);
  });
}

function validateBook(body) {
  if (!body || typeof body.title !== 'string' || body.title.trim() === '' ||
      typeof body.author !== 'string' || body.author.trim() === '') {
    return 'title and author are required and must not be empty';
  }
  return null;
}

function parseYear(value) {
  if (value === null || value === undefined || value === '') return null;
  const n = Number(value);
  return Number.isFinite(n) && Number.isInteger(n) ? n : null;
}

function parseRead(value) {
  if (typeof value === 'boolean') return value ? 1 : 0;
  if (value === 'true' || value === 1 || value === '1') return 1;
  return 0;
}

const server = createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://${req.headers.host}`);
    const parts = url.pathname.split('/').filter(Boolean);

    if (parts[0] !== 'api' || parts[1] !== 'books' || parts.length > 3) {
      return sendJson(res, 404, { error: 'Not found' });
    }

    if (parts.length === 2) {
      if (req.method === 'GET') {
        const rows = db.prepare('SELECT * FROM books ORDER BY id').all();
        return sendJson(res, 200, rows.map(rowToBook));
      }
      if (req.method === 'POST') {
        const body = await readBody(req);
        const err = validateBook(body);
        if (err) return sendJson(res, 400, { error: err });
        const info = db.prepare(
          'INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)'
        ).run(body.title.trim(), body.author.trim(), parseYear(body.year), parseRead(body.read));
        const row = db.prepare('SELECT * FROM books WHERE id = ?').get(info.lastInsertRowid);
        return sendJson(res, 201, rowToBook(row));
      }
      return sendJson(res, 404, { error: 'Not found' });
    }

    // /api/books/:id
    const id = Number(parts[2]);
    if (!Number.isInteger(id)) return sendJson(res, 404, { error: 'Book not found' });

    if (req.method === 'GET') {
      const row = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      if (!row) return sendJson(res, 404, { error: 'Book not found' });
      return sendJson(res, 200, rowToBook(row));
    }

    if (req.method === 'PUT') {
      const existing = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      if (!existing) return sendJson(res, 404, { error: 'Book not found' });
      const body = await readBody(req);
      const err = validateBook(body);
      if (err) return sendJson(res, 400, { error: err });
      db.prepare(
        'UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?'
      ).run(
        body.title.trim(),
        body.author.trim(),
        parseYear(body.year),
        parseRead(body.read),
        id
      );
      const row = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      return sendJson(res, 200, rowToBook(row));
    }

    if (req.method === 'DELETE') {
      const info = db.prepare('DELETE FROM books WHERE id = ?').run(id);
      if (info.changes === 0) return sendJson(res, 404, { error: 'Book not found' });
      return sendJson(res, 200, { success: true });
    }

    return sendJson(res, 404, { error: 'Not found' });
  } catch (e) {
    if (e.message === 'Invalid JSON') return sendJson(res, 400, { error: 'Invalid JSON' });
    console.error(e);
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
    "@vitejs/plugin-react": "^4.6.0",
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
import './styles.css';

createRoot(document.getElementById('root')).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
```

### client/src/App.jsx
```jsx
import { useState, useEffect } from 'react';

export default function App() {
  const [books, setBooks] = useState([]);
  const [error, setError] = useState('');
  const [form, setForm] = useState({ title: '', author: '', year: '', read: false });
  const [editingId, setEditingId] = useState(null);

  async function loadBooks() {
    try {
      const res = await fetch('/api/books');
      if (!res.ok) throw new Error('Failed to load books');
      setBooks(await res.json());
      setError('');
    } catch (e) {
      setError(e.message);
    }
  }

  useEffect(() => { loadBooks(); }, []);

  function setField(name, value) {
    setForm(prev => ({ ...prev, [name]: value }));
  }

  function resetForm() {
    setForm({ title: '', author: '', year: '', read: false });
    setEditingId(null);
  }

  async function handleSubmit(e) {
    e.preventDefault();
    setError('');
    const payload = {
      title: form.title,
      author: form.author,
      year: form.year === '' ? null : Number(form.year),
      read: Boolean(form.read),
    };
    const res = editingId
      ? await fetch(`/api/books/${editingId}`, { method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload) })
      : await fetch('/api/books', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload) });
    if (!res.ok) {
      const data = await res.json().catch(() => ({}));
      setError(data.error || 'Request failed');
      return;
    }
    resetForm();
    loadBooks();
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

  async function toggleRead(book) {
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
    if (res.ok) loadBooks();
  }

  async function deleteBook(id) {
    const res = await fetch(`/api/books/${id}`, { method: 'DELETE' });
    if (res.ok) {
      if (editingId === id) resetForm();
      loadBooks();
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
          <input value={form.title} onChange={e => setField('title', e.target.value)} required />
        </label>
        <label>
          Author
          <input value={form.author} onChange={e => setField('author', e.target.value)} required />
        </label>
        <label>
          Year
          <input type="number" value={form.year} onChange={e => setField('year', e.target.value)} />
        </label>
        <label className="checkbox">
          <input type="checkbox" checked={form.read} onChange={e => setField('read', e.target.checked)} />
          Read
        </label>
        <button type="submit">{editingId ? 'Update' : 'Create'}</button>
        {editingId && <button type="button" onClick={resetForm}>Cancel</button>}
      </form>

      <table>
        <thead>
          <tr><th>ID</th><th>Title</th><th>Author</th><th>Year</th><th>Read</th><th>Actions</th></tr>
        </thead>
        <tbody>
          {books.map(book => (
            <tr key={book.id}>
              <td>{book.id}</td>
              <td>{book.title}</td>
              <td>{book.author}</td>
              <td>{book.year ?? ''}</td>
              <td>
                <input type="checkbox" checked={Boolean(book.read)} onChange={() => toggleRead(book)} aria-label={`Toggle read for ${book.title}`} />
                {book.read ? ' Yes' : ' No'}
              </td>
              <td>
                <button onClick={() => startEdit(book)}>Edit</button>{' '}
                <button onClick={() => deleteBook(book.id)}>Delete</button>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {books.length === 0 && <p>No books yet.</p>}
    </main>
  );
}
```

### client/src/styles.css
```css
body { font-family: system-ui, sans-serif; margin: 2rem; }
main { max-width: 900px; margin: 0 auto; }
form { display: flex; flex-direction: column; gap: 0.75rem; max-width: 420px; margin-bottom: 2rem; }
label { display: flex; flex-direction: column; gap: 0.25rem; }
label.checkbox { flex-direction: row; align-items: center; }
input { padding: 0.5rem; }
button { padding: 0.5rem 1rem; cursor: pointer; }
table { border-collapse: collapse; width: 100%; }
th, td { border: 1px solid #ccc; padding: 0.5rem; text-align: left; }
.error { color: red; }
```

### README.md
```markdown
# Books CRUD App

A full-stack CRUD app managing a single `books` table.

## Backend

```sh
cd server
npm install
npm start
```

The API listens on port `3001` by default (set `PORT` to change it) and stores data in `server/data.db`.

## Frontend

```sh
cd client
npm install
npm run dev
```

Open the URL printed by Vite (usually http://localhost:5173). The dev server proxies `/api` to `http://localhost:3001`.

To build the frontend:

```sh
cd client
npm run build
```
```