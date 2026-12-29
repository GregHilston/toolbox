### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "main": "server.js",
  "scripts": {
    "start": "node server.js"
  },
  "engines": {
    "node": ">=22"
  }
}
```

### server/server.js
```js
import { createServer } from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const __dirname = dirname(fileURLToPath(import.meta.url));
const PORT = Number(process.env.PORT) || 3001;

const db = new DatabaseSync(join(__dirname, 'data.db'));
db.exec(`
  CREATE TABLE IF NOT EXISTS books (
    id INTEGER PRIMARY KEY,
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
    year: row.year ?? null,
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
    req.on('data', (chunk) => { data += chunk; });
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
  const title = typeof body.title === 'string' ? body.title.trim() : '';
  const author = typeof body.author === 'string' ? body.author.trim() : '';
  if (!title || !author) return { error: 'title and author are required and must not be empty' };

  let year = null;
  if (body.year !== undefined && body.year !== null && body.year !== '') {
    year = Number(body.year);
    if (!Number.isInteger(year)) return { error: 'year must be an integer' };
  }

  let read = false;
  if (body.read !== undefined) {
    if (typeof body.read === 'boolean') read = body.read;
    else if (body.read === 0 || body.read === 1) read = Boolean(body.read);
    else if (typeof body.read === 'string') read = body.read.toLowerCase() === 'true';
    else return { error: 'read must be a boolean' };
  }

  return { title, author, year, read };
}

const server = createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://${req.headers.host}`);
    const parts = url.pathname.split('/').filter(Boolean); // ['api','books'] or ['api','books',id]

    if (parts[0] !== 'api' || parts[1] !== 'books' || parts.length > 3) {
      return sendJson(res, 404, { error: 'Not found' });
    }

    if (parts.length === 2) {
      // /api/books
      if (req.method === 'GET') {
        const rows = db.prepare('SELECT * FROM books ORDER BY id').all();
        return sendJson(res, 200, rows.map(rowToBook));
      }
      if (req.method === 'POST') {
        let body;
        try { body = await readBody(req); } catch { return sendJson(res, 400, { error: 'Invalid JSON' }); }
        const parsed = validateBook(body);
        if (parsed.error) return sendJson(res, 400, { error: parsed.error });
        const result = db.prepare(
          'INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)'
        ).run(parsed.title, parsed.author, parsed.year, parsed.read ? 1 : 0);
        const book = rowToBook(db.prepare('SELECT * FROM books WHERE id = ?').get(Number(result.lastInsertRowid)));
        return sendJson(res, 201, book);
      }
      return sendJson(res, 405, { error: 'Method not allowed' });
    }

    // /api/books/:id
    const id = Number(parts[2]);
    if (!Number.isInteger(id)) return sendJson(res, 404, { error: 'Book not found' });

    if (req.method === 'GET') {
      const book = rowToBook(db.prepare('SELECT * FROM books WHERE id = ?').get(id));
      if (!book) return sendJson(res, 404, { error: 'Book not found' });
      return sendJson(res, 200, book);
    }

    if (req.method === 'PUT') {
      const existing = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      if (!existing) return sendJson(res, 404, { error: 'Book not found' });
      let body;
      try { body = await readBody(req); } catch { return sendJson(res, 400, { error: 'Invalid JSON' }); }
      const parsed = validateBook(body);
      if (parsed.error) return sendJson(res, 400, { error: parsed.error });
      db.prepare('UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?')
        .run(parsed.title, parsed.author, parsed.year, parsed.read ? 1 : 0, id);
      return sendJson(res, 200, rowToBook(db.prepare('SELECT * FROM books WHERE id = ?').get(id)));
    }

    if (req.method === 'DELETE') {
      const existing = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
      if (!existing) return sendJson(res, 404, { error: 'Book not found' });
      db.prepare('DELETE FROM books WHERE id = ?').run(id);
      return sendJson(res, 200, { success: true, id });
    }

    return sendJson(res, 405, { error: 'Method not allowed' });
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
  const [loading, setLoading] = useState(false);

  async function loadBooks() {
    try {
      const res = await fetch('/api/books');
      if (!res.ok) throw new Error('Failed to load books');
      setBooks(await res.json());
    } catch (e) {
      setError(e.message);
    }
  }

  useEffect(() => { loadBooks(); }, []);

  function updateField(name, value) {
    setForm((f) => ({ ...f, [name]: value }));
  }

  function startEdit(book) {
    setEditingId(book.id);
    setForm({
      title: book.title,
      author: book.author,
      year: book.year ?? '',
      read: Boolean(book.read),
    });
    setError('');
  }

  function cancelEdit() {
    setEditingId(null);
    setForm(emptyForm);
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
    setLoading(true);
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
      cancelEdit();
      await loadBooks();
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  async function toggleRead(book) {
    const res = await fetch(`/api/books/${book.id}`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        title: book.title,
        author: book.author,
        year: book.year ?? null,
        read: !book.read,
      }),
    });
    if (res.ok) {
      const updated = await res.json();
      setBooks((prev) => prev.map((b) => (b.id === updated.id ? updated : b)));
    } else {
      setError('Failed to update read status.');
    }
  }

  async function handleDelete(id) {
    if (!window.confirm('Delete this book?')) return;
    const res = await fetch(`/api/books/${id}`, { method: 'DELETE' });
    if (res.ok) {
      setBooks((prev) => prev.filter((b) => b.id !== id));
      if (editingId === id) cancelEdit();
    } else {
      setError('Failed to delete book.');
    }
  }

  return (
    <main className="container">
      <h1>Books</h1>

      <form onSubmit={handleSubmit} className="form">
        <h2>{editingId ? 'Edit Book' : 'Add Book'}</h2>
        <label>
          Title *
          <input value={form.title} onChange={(e) => updateField('title', e.target.value)} />
        </label>
        <label>
          Author *
          <input value={form.author} onChange={(e) => updateField('author', e.target.value)} />
        </label>
        <label>
          Year
          <input
            type="number"
            value={form.year}
            onChange={(e) => updateField('year', e.target.value)}
          />
        </label>
        <label className="checkbox">
          <input
            type="checkbox"
            checked={form.read}
            onChange={(e) => updateField('read', e.target.checked)}
          />
          Read
        </label>
        {error && <p className="error">{error}</p>}
        <div className="actions">
          <button type="submit" disabled={loading}>
            {loading ? 'Saving...' : editingId ? 'Update' : 'Create'}
          </button>
          {editingId && (
            <button type="button" onClick={cancelEdit}>Cancel</button>
          )}
        </div>
      </form>

      <table>
        <thead>
          <tr>
            <th>ID</th><th>Title</th><th>Author</th><th>Year</th><th>Read</th><th>Actions</th>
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
            <tr><td colSpan="6">No books yet.</td></tr>
          )}
        </tbody>
      </table>
    </main>
  );
}
```

### client/src/index.css
```css
* { box-sizing: border-box; }
body { font-family: system-ui, sans-serif; margin: 0; background: #f5f5f5; color: #222; }
.container { max-width: 900px; margin: 2rem auto; padding: 0 1rem; }
.form { display: grid; gap: 0.75rem; background: white; padding: 1rem; border-radius: 8px; margin-bottom: 1.5rem; }
.form label { display: grid; gap: 0.25rem; }
.form label.checkbox { display: flex; align-items: center; gap: 0.5rem; }
input { padding: 0.5rem; border: 1px solid #ccc; border-radius: 4px; }
button { padding: 0.4rem 0.8rem; cursor: pointer; }
.actions { display: flex; gap: 0.5rem; }
.error { color: #b00020; margin: 0; }
table { width: 100%; border-collapse: collapse; background: white; }
th, td { border: 1px solid #ddd; padding: 0.5rem; text-align: left; }
```

### README.md
```markdown
# Books CRUD App

Full-stack CRUD app managing a `books` table (id, title, author, year, read).

## Backend

```bash
cd server
npm install
npm start
```

API listens on `PORT` (default `3001`) and stores data in `server/data.db`.

## Frontend

```bash
cd client
npm install
npm run dev
```

UI runs on Vite dev server (default `http://localhost:5173`) and proxies `/api` to `http://localhost:3001`.

Build the frontend with:

```bash
cd client
npm run build
```
```