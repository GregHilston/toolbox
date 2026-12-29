### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "description": "REST API for managing books, backed by SQLite",
  "type": "module",
  "main": "index.js",
  "scripts": {
    "start": "node index.js"
  },
  "engines": {
    "node": ">=22"
  },
  "dependencies": {
    "express": "^4.21.2"
  }
}
```

### server/index.js
```js
import express from 'express';
import { DatabaseSync } from 'node:sqlite';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const app = express();
const PORT = process.env.PORT || 3001;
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

app.use(express.json());

function isNonEmptyString(value) {
  return typeof value === 'string' && value.trim().length > 0;
}

function parseYear(value) {
  if (value === undefined || value === null || value === '') {
    return null;
  }
  const num = Number(value);
  if (Number.isNaN(num)) {
    return null;
  }
  return Math.trunc(num);
}

function formatBook(row) {
  if (!row) return null;
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    year: row.year === undefined ? null : row.year,
    read: Boolean(row.read),
  };
}

function parseId(req, res) {
  const id = Number(req.params.id);
  if (!Number.isInteger(id)) {
    res.status(404).json({ error: 'Book not found' });
    return null;
  }
  return id;
}

function findBook(id) {
  const row = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
  return row || null;
}

app.get('/api/books', (req, res) => {
  const rows = db.prepare('SELECT * FROM books ORDER BY id ASC').all();
  res.json(rows.map(formatBook));
});

app.get('/api/books/:id', (req, res) => {
  const id = parseId(req, res);
  if (id === null) return;
  const book = findBook(id);
  if (!book) {
    return res.status(404).json({ error: 'Book not found' });
  }
  res.json(formatBook(book));
});

app.post('/api/books', (req, res) => {
  const body = req.body || {};
  if (!isNonEmptyString(body.title) || !isNonEmptyString(body.author)) {
    return res.status(400).json({ error: 'Title and author are required' });
  }

  const info = db
    .prepare('INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)')
    .run(
      body.title.trim(),
      body.author.trim(),
      parseYear(body.year),
      body.read ? 1 : 0
    );

  const book = findBook(Number(info.lastInsertRowid));
  res.status(201).json(formatBook(book));
});

app.put('/api/books/:id', (req, res) => {
  const id = parseId(req, res);
  if (id === null) return;

  const existing = findBook(id);
  if (!existing) {
    return res.status(404).json({ error: 'Book not found' });
  }

  const body = req.body || {};
  if (!isNonEmptyString(body.title) || !isNonEmptyString(body.author)) {
    return res.status(400).json({ error: 'Title and author are required' });
  }

  const year = 'year' in body ? parseYear(body.year) : existing.year;
  const read = 'read' in body ? (body.read ? 1 : 0) : existing.read;

  db.prepare('UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?').run(
    body.title.trim(),
    body.author.trim(),
    year,
    read,
    id
  );

  const updated = findBook(id);
  res.json(formatBook(updated));
});

app.delete('/api/books/:id', (req, res) => {
  const id = parseId(req, res);
  if (id === null) return;

  const existing = findBook(id);
  if (!existing) {
    return res.status(404).json({ error: 'Book not found' });
  }

  db.prepare('DELETE FROM books WHERE id = ?').run(id);
  res.json({ success: true, deletedId: id });
});

// Handle malformed JSON bodies
app.use((err, req, res, next) => {
  if (err instanceof SyntaxError && err.status === 400 && 'body' in err) {
    return res.status(400).json({ error: 'Invalid JSON' });
  }
  next(err);
});

app.use((req, res) => {
  res.status(404).json({ error: 'Not found' });
});

app.listen(PORT, () => {
  console.log(`Server listening on port ${PORT}`);
});
```

### client/package.json
```json
{
  "name": "books-client",
  "version": "1.0.0",
  "description": "React frontend for managing books",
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
      '/api': {
        target: 'http://localhost:3001',
        changeOrigin: true,
      },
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

const emptyForm = { title: '', author: '', year: '', read: false };

export default function App() {
  const [books, setBooks] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [form, setForm] = useState(emptyForm);
  const [editingId, setEditingId] = useState(null);

  async function loadBooks() {
    try {
      setLoading(true);
      const res = await fetch('/api/books');
      if (!res.ok) {
        throw new Error('Failed to load books');
      }
      const data = await res.json();
      setBooks(Array.isArray(data) ? data : []);
      setError('');
    } catch (err) {
      setError(err.message || 'Failed to load books');
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadBooks();
  }, []);

  function updateField(name, value) {
    setForm((prev) => ({ ...prev, [name]: value }));
  }

  function resetForm() {
    setForm(emptyForm);
    setEditingId(null);
  }

  async function handleSubmit(event) {
    event.preventDefault();
    if (!form.title.trim() || !form.author.trim()) {
      setError('Title and author are required');
      return;
    }

    const payload = {
      title: form.title.trim(),
      author: form.author.trim(),
      year: form.year === '' ? null : Number.parseInt(form.year, 10),
      read: Boolean(form.read),
    };

    try {
      const url = editingId ? `/api/books/${editingId}` : '/api/books';
      const res = await fetch(url, {
        method: editingId ? 'PUT' : 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });

      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || 'Failed to save book');
      }

      resetForm();
      await loadBooks();
    } catch (err) {
      setError(err.message || 'Failed to save book');
    }
  }

  function startEdit(book) {
    setEditingId(book.id);
    setForm({
      title: book.title || '',
      author: book.author || '',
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
          year: book.year ?? null,
          read: !book.read,
        }),
      });
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || 'Failed to update book');
      }
      await loadBooks();
    } catch (err) {
      setError(err.message || 'Failed to update book');
    }
  }

  async function deleteBook(id) {
    try {
      const res = await fetch(`/api/books/${id}`, { method: 'DELETE' });
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || 'Failed to delete book');
      }
      if (editingId === id) {
        resetForm();
      }
      await loadBooks();
    } catch (err) {
      setError(err.message || 'Failed to delete book');
    }
  }

  return (
    <main className="container">
      <h1>Books</h1>

      <form className="book-form" onSubmit={handleSubmit}>
        <h2>{editingId ? 'Edit Book' : 'Add a Book'}</h2>
        {error && <p className="error">{error}</p>}
        <label>
          Title
          <input
            name="title"
            aria-label="Title"
            value={form.title}
            onChange={(e) => updateField('title', e.target.value)}
            required
          />
        </label>
        <label>
          Author
          <input
            name="author"
            aria-label="Author"
            value={form.author}
            onChange={(e) => updateField('author', e.target.value)}
            required
          />
        </label>
        <label>
          Year
          <input
            name="year"
            aria-label="Year"
            type="number"
            value={form.year}
            onChange={(e) => updateField('year', e.target.value)}
          />
        </label>
        <label className="checkbox">
          <input
            name="read"
            aria-label="Read"
            type="checkbox"
            checked={form.read}
            onChange={(e) => updateField('read', e.target.checked)}
          />
          Read
        </label>
        <div className="actions">
          <button type="submit">{editingId ? 'Update Book' : 'Add Book'}</button>
          {editingId && (
            <button type="button" onClick={resetForm}>
              Cancel
            </button>
          )}
        </div>
      </form>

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
                <td>{book.year === null || book.year === undefined ? '' : book.year}</td>
                <td>{book.read ? 'Yes' : 'No'}</td>
                <td>
                  <button type="button" onClick={() => startEdit(book)}>
                    Edit
                  </button>{' '}
                  <button type="button" onClick={() => toggleRead(book)}>
                    {book.read ? 'Mark Unread' : 'Mark Read'}
                  </button>{' '}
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
* {
  box-sizing: border-box;
}

body {
  margin: 0;
  font-family: system-ui, -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif;
  background: #f6f6f8;
  color: #222;
}

.container {
  max-width: 900px;
  margin: 0 auto;
  padding: 2rem 1rem 4rem;
}

.book-form {
  display: flex;
  flex-direction: column;
  gap: 0.75rem;
  background: #fff;
  border: 1px solid #ddd;
  border-radius: 8px;
  padding: 1rem;
  margin-bottom: 1.5rem;
}

.book-form h2 {
  margin: 0;
}

.book-form label {
  display: flex;
  flex-direction: column;
  gap: 0.25rem;
  font-weight: 600;
}

.book-form label.checkbox {
  flex-direction: row;
  align-items: center;
}

input[type='text'],
input[type='number'] {
  padding: 0.5rem;
  border: 1px solid #ccc;
  border-radius: 4px;
}

button {
  padding: 0.45rem 0.8rem;
  border: 1px solid #ccc;
  border-radius: 4px;
  background: #fff;
  cursor: pointer;
}

button:hover {
  background: #eee;
}

.actions {
  display: flex;
  gap: 0.5rem;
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
  padding: 0.5rem;
  text-align: left;
}

th {
  background: #eee;
}
```

### README.md
```md
# Books CRUD App

A small full-stack CRUD app for managing a `books` table.

- **Backend:** Node.js + Express REST API using SQLite (built-in `node:sqlite`), stored in `server/data.db`
- **Frontend:** React + Vite, proxying `/api` to `http://localhost:3001`

## Run the backend

```sh
cd server
npm install
npm start
```

The API listens on the port in the `PORT` environment variable (default `3001`).

## Run the frontend

```sh
cd client
npm install
npm run dev
```

Open the URL printed by Vite (usually http://localhost:5173).

## Build the frontend

```sh
cd client
npm run build
```

## API

- `GET /api/books` — list all books
- `GET /api/books/:id` — get one book (404 if unknown)
- `POST /api/books` — create a book (400 if title or author is missing/empty)
- `PUT /api/books/:id` — update a book (404 if unknown, 400 if title or author is missing/empty)
- `DELETE /api/books/:id` — delete a book (404 if unknown)
```
