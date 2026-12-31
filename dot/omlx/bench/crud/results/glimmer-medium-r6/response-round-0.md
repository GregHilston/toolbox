### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "description": "REST API for managing books with SQLite",
  "type": "module",
  "main": "server.js",
  "scripts": {
    "start": "node server.js"
  },
  "dependencies": {
    "express": "^4.21.2"
  }
}
```

### server/server.js
```javascript
import express from 'express';
import { DatabaseSync } from 'node:sqlite';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = process.env.PORT ? Number(process.env.PORT) : 3001;

const dbPath = path.join(__dirname, 'data.db');
const db = new DatabaseSync(dbPath);

db.exec(`
  CREATE TABLE IF NOT EXISTS books (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    author TEXT NOT NULL,
    year INTEGER,
    read INTEGER NOT NULL DEFAULT 0
  )
`);

const app = express();
app.use(express.json());

function formatBook(row) {
  if (!row) return null;
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    year: row.year === null || row.year === undefined ? null : row.year,
    read: Boolean(row.read),
  };
}

function isValidId(id) {
  return /^\d+$/.test(String(id));
}

function validateBookInput(body) {
  if (!body || typeof body !== 'object') {
    return { error: 'Request body must be a JSON object' };
  }

  if (
    typeof body.title !== 'string' ||
    body.title.trim() === '' ||
    typeof body.author !== 'string' ||
    body.author.trim() === ''
  ) {
    return { error: 'title and author are required and must not be empty' };
  }

  let year = null;
  if (body.year !== undefined && body.year !== null && body.year !== '') {
    const parsed = Number(body.year);
    if (!Number.isInteger(parsed)) {
      return { error: 'year must be an integer' };
    }
    year = parsed;
  }

  const read = body.read === true || body.read === 1 || body.read === 'true';

  return {
    title: body.title.trim(),
    author: body.author.trim(),
    year,
    read: read ? 1 : 0,
  };
}

// GET /api/books
app.get('/api/books', (req, res) => {
  try {
    const rows = db.prepare('SELECT * FROM books ORDER BY id ASC').all();
    res.json(rows.map(formatBook));
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

// GET /api/books/:id
app.get('/api/books/:id', (req, res) => {
  if (!isValidId(req.params.id)) {
    return res.status(404).json({ error: 'Book not found' });
  }
  try {
    const row = db.prepare('SELECT * FROM books WHERE id = ?').get(Number(req.params.id));
    if (!row) {
      return res.status(404).json({ error: 'Book not found' });
    }
    res.json(formatBook(row));
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

// POST /api/books
app.post('/api/books', (req, res) => {
  const validated = validateBookInput(req.body);
  if (validated.error) {
    return res.status(400).json({ error: validated.error });
  }
  try {
    const result = db
      .prepare('INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)')
      .run(validated.title, validated.author, validated.year, validated.read);
    const row = db.prepare('SELECT * FROM books WHERE id = ?').get(Number(result.lastInsertRowid));
    res.status(201).json(formatBook(row));
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

// PUT /api/books/:id
app.put('/api/books/:id', (req, res) => {
  if (!isValidId(req.params.id)) {
    return res.status(404).json({ error: 'Book not found' });
  }
  const id = Number(req.params.id);

  const existing = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
  if (!existing) {
    return res.status(404).json({ error: 'Book not found' });
  }

  const validated = validateBookInput(req.body);
  if (validated.error) {
    return res.status(400).json({ error: validated.error });
  }

  try {
    db.prepare('UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?')
      .run(validated.title, validated.author, validated.year, validated.read, id);
    const row = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
    res.json(formatBook(row));
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

// DELETE /api/books/:id
app.delete('/api/books/:id', (req, res) => {
  if (!isValidId(req.params.id)) {
    return res.status(404).json({ error: 'Book not found' });
  }
  const id = Number(req.params.id);

  const existing = db.prepare('SELECT * FROM books WHERE id = ?').get(id);
  if (!existing) {
    return res.status(404).json({ error: 'Book not found' });
  }

  try {
    db.prepare('DELETE FROM books WHERE id = ?').run(id);
    res.json({ message: 'Book deleted', book: formatBook(existing) });
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

// JSON parse errors
app.use((err, req, res, next) => {
  if (err instanceof SyntaxError && err.status === 400 && 'body' in err) {
    return res.status(400).json({ error: 'Invalid JSON' });
  }
  return next(err);
});

// Fallback 404 for API routes
app.use('/api', (req, res) => {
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
    "vite": "^6.0.3"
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

const emptyForm = { title: '', author: '', year: '', read: false };

export default function App() {
  const [books, setBooks] = useState([]);
  const [form, setForm] = useState(emptyForm);
  const [editingId, setEditingId] = useState(null);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);

  async function fetchBooks() {
    try {
      const res = await fetch('/api/books');
      if (!res.ok) throw new Error('Failed to load books');
      const data = await res.json();
      setBooks(Array.isArray(data) ? data : []);
      setError('');
    } catch (err) {
      setError('Failed to load books.');
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    fetchBooks();
  }, []);

  function handleChange(e) {
    const { name, value, type, checked } = e.target;
    setForm((prev) => ({
      ...prev,
      [name]: type === 'checkbox' ? checked : value,
    }));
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

    try {
      const url = editingId ? `/api/books/${editingId}` : '/api/books';
      const method = editingId ? 'PUT' : 'POST';
      const res = await fetch(url, {
        method,
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });

      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || 'Failed to save book.');
      }

      setForm(emptyForm);
      setEditingId(null);
      await fetchBooks();
    } catch (err) {
      setError(err.message || 'Failed to save book.');
    }
  }

  function handleEdit(book) {
    setEditingId(book.id);
    setForm({
      title: book.title || '',
      author: book.author || '',
      year: book.year === null || book.year === undefined ? '' : String(book.year),
      read: Boolean(book.read),
    });
    setError('');
  }

  function handleCancelEdit() {
    setEditingId(null);
    setForm(emptyForm);
    setError('');
  }

  async function handleToggle(book) {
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
      if (!res.ok) throw new Error('Failed to update book.');
      await fetchBooks();
    } catch {
      setError('Failed to update book.');
    }
  }

  async function handleDelete(id) {
    try {
      const res = await fetch(`/api/books/${id}`, { method: 'DELETE' });
      if (!res.ok) throw new Error('Failed to delete book.');
      if (editingId === id) {
        setEditingId(null);
        setForm(emptyForm);
      }
      await fetchBooks();
    } catch {
      setError('Failed to delete book.');
    }
  }

  return (
    <main className="container">
      <h1>Books</h1>

      <form onSubmit={handleSubmit} className="book-form">
        <h2>{editingId ? 'Edit Book' : 'Add Book'}</h2>
        {error && <p className="error">{error}</p>}
        <label>
          Title *
          <input
            type="text"
            name="title"
            value={form.title}
            onChange={handleChange}
            required
            placeholder="Title"
          />
        </label>
        <label>
          Author *
          <input
            type="text"
            name="author"
            value={form.author}
            onChange={handleChange}
            required
            placeholder="Author"
          />
        </label>
        <label>
          Year
          <input
            type="number"
            name="year"
            value={form.year}
            onChange={handleChange}
            placeholder="Year"
          />
        </label>
        <label className="checkbox">
          <input
            type="checkbox"
            name="read"
            checked={form.read}
            onChange={handleChange}
          />
          Read
        </label>
        <div className="actions">
          <button type="submit">{editingId ? 'Update Book' : 'Create Book'}</button>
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
                <td>{book.year === null || book.year === undefined ? '' : book.year}</td>
                <td>{book.read ? 'Yes' : 'No'}</td>
                <td className="actions">
                  <button type="button" onClick={() => handleToggle(book)}>
                    {book.read ? 'Mark as Unread' : 'Mark as Read'}
                  </button>
                  <button type="button" onClick={() => handleEdit(book)}>
                    Edit
                  </button>
                  <button type="button" onClick={() => handleDelete(book.id)}>
                    Delete
                  </button>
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
  background: #f6f7f9;
  color: #1f2937;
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
  border: 1px solid #ddd;
  border-radius: 8px;
  padding: 16px;
  margin-bottom: 24px;
}

.book-form h2 {
  margin: 0;
}

.book-form label {
  display: flex;
  flex-direction: column;
  gap: 4px;
  font-weight: 600;
}

.book-form label.checkbox {
  flex-direction: row;
  align-items: center;
  gap: 8px;
}

.book-form input[type='text'],
.book-form input[type='number'] {
  padding: 8px;
  border: 1px solid #ccc;
  border-radius: 4px;
}

.actions {
  display: flex;
  gap: 8px;
  flex-wrap: wrap;
}

button {
  padding: 8px 12px;
  border: 1px solid #ccc;
  border-radius: 4px;
  background: #fff;
  cursor: pointer;
}

button:hover {
  background: #eef2f7;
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
  background: #eef2f7;
}

.error {
  color: #b91c1c;
  margin: 0;
}
```

### README.md
```markdown
# Books CRUD App

A small full-stack CRUD web app for managing books.

- Backend: Node.js + Express REST API with SQLite (`server/data.db`)
- Frontend: React + Vite (`client/`)

## Run the backend

```bash
cd server
npm install
npm start
```

The API listens on port `3001` by default. Set the `PORT` environment variable to use a different port.

## Run the frontend

In a separate terminal:

```bash
cd client
npm install
npm run dev
```

Then open the URL printed by Vite (usually http://localhost:5173). The Vite dev server proxies `/api` requests to http://localhost:3001.

## Build the frontend

```bash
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
