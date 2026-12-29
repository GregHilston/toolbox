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
const stmtGetById = db.prepare('SELECT id, title, author, year, read FROM books WHERE id = ?');
const stmtGetAll = db.prepare('SELECT id, title, author, year, read FROM books ORDER BY id');
const stmtUpdate = db.prepare(
  'UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?'
);
const stmtDelete = db.prepare('DELETE FROM books WHERE id = ?');

function sendJson(res, status, data) {
  if (res.writableEnded) return;
  const body = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
  });
  res.end(body);
}

function rowToBook(row) {
  if (!row) return null;
  let year = null;
  if (row.year !== null && row.year !== undefined && row.year !== '') {
    const y = Number(row.year);
    year = Number.isFinite(y) ? y : null;
  }
  return {
    id: Number(row.id),
    title: String(row.title),
    author: String(row.author),
    year,
    read: Boolean(row.read),
  };
}

function parseId(raw) {
  if (!/^\d+$/.test(String(raw))) return null;
  const n = Number(raw);
  return Number.isSafeInteger(n) ? n : null;
}

function requiredText(value) {
  if (value === undefined || value === null) return null;
  const str = String(value).trim();
  return str === '' ? null : str;
}

function normalizeYear(value) {
  if (value === undefined || value === null || value === '') return null;
  const num = Number(value);
  return Number.isFinite(num) ? num : null;
}

function normalizeRead(value) {
  return value === true || value === 1 || value === '1' || value === 'true' ? 1 : 0;
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    let tooLarge = false;
    req.setEncoding('utf8');
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 1_000_000) tooLarge = true;
    });
    req.on('end', () => {
      if (tooLarge) return reject(new Error('Request body too large'));
      if (data.trim() === '') return resolve({});
      try {
        const parsed = JSON.parse(data);
        if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
          return reject(new Error('JSON body must be an object'));
        }
        resolve(parsed);
      } catch {
        reject(new SyntaxError('Invalid JSON body'));
      }
    });
    req.on('error', reject);
  });
}

function fetchBook(id) {
  // NOTE: parameters are passed as separate arguments (never as an array).
  return stmtGetById.get(id) || null;
}

const server = http.createServer(async (req, res) => {
  let pathname = '/';
  try {
    const url = new URL(req.url, 'http://localhost');
    pathname = url.pathname.replace(/\/+$/, '') || '/';
  } catch {
    return sendJson(res, 400, { error: 'Malformed URL' });
  }

  const method = (req.method || 'GET').toUpperCase();

  try {
    // ---------- collection: /api/books ----------
    if (pathname === '/api/books') {
      if (method === 'GET') {
        const rows = stmtGetAll.all();
        return sendJson(res, 200, rows.map(rowToBook));
      }

      if (method === 'POST') {
        let body;
        try {
          body = await readBody(req);
        } catch (err) {
          return sendJson(res, 400, { error: err.message || 'Invalid request body' });
        }

        const title = requiredText(body.title);
        const author = requiredText(body.author);
        if (title === null || author === null) {
          return sendJson(res, 400, { error: 'title and author are required' });
        }

        const year = normalizeYear(body.year);
        const read = normalizeRead(body.read);

        const info = stmtInsert.run(title, author, year, read);
        const id = Number(info.lastInsertRowid);
        const created = rowToBook(fetchBook(id));

        return sendJson(res, 201, created);
      }

      return sendJson(res, 405, { error: 'Method not allowed' });
    }

    // ---------- item: /api/books/:id ----------
    const itemMatch = pathname.match(/^\/api\/books\/([^/]+)$/);
    if (itemMatch) {
      const id = parseId(decodeURIComponent(itemMatch[1]));
      if (id === null) {
        return sendJson(res, 400, { error: 'Invalid id' });
      }

      const existing = fetchBook(id);
      if (!existing) {
        return sendJson(res, 404, { error: 'Book not found' });
      }

      if (method === 'GET') {
        return sendJson(res, 200, rowToBook(existing));
      }

      if (method === 'PUT' || method === 'PATCH') {
        let body;
        try {
          body = await readBody(req);
        } catch (err) {
          return sendJson(res, 400, { error: err.message || 'Invalid request body' });
        }

        const title = requiredText(body.title);
        const author = requiredText(body.author);
        if (title === null || author === null) {
          return sendJson(res, 400, { error: 'title and author are required' });
        }

        const year = normalizeYear(body.year);
        const read = normalizeRead(body.read);

        stmtUpdate.run(title, author, year, read, id);
        const updated = rowToBook(fetchBook(id));

        return sendJson(res, 200, updated);
      }

      if (method === 'DELETE') {
        stmtDelete.run(id);
        return sendJson(res, 200, { success: true, id });
      }

      return sendJson(res, 405, { error: 'Method not allowed' });
    }

    return sendJson(res, 404, { error: 'Not found' });
  } catch (err) {
    console.error(`[book-api] ${method} ${pathname} failed:`, err);
    return sendJson(res, 500, {
      error: 'Internal server error',
      detail: err && err.message ? String(err.message) : String(err),
    });
  }
});

server.listen(PORT, () => {
  console.log(`Book API listening on http://localhost:${PORT}`);
  console.log(`Using SQLite database at ${DB_PATH}`);
});
```

### client/src/App.jsx
```jsx
import { useEffect, useState } from 'react';

const EMPTY_FORM = { title: '', author: '', year: '', read: false };

async function readResponse(res) {
  let data = null;
  try {
    data = await res.json();
  } catch {
    data = null;
  }
  if (!res.ok) {
    const message =
      data && typeof data.error === 'string' ? data.error : `Request failed (${res.status})`;
    throw new Error(message);
  }
  return data;
}

export default function App() {
  const [books, setBooks] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [form, setForm] = useState(EMPTY_FORM);
  const [editingId, setEditingId] = useState(null);

  async function loadBooks() {
    try {
      setError('');
      const res = await fetch('/api/books');
      const data = await readResponse(res);
      setBooks(Array.isArray(data) ? data : []);
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadBooks();
  }, []);

  function handleChange(event) {
    const { name, value, type, checked } = event.target;
    setForm((prev) => ({
      ...prev,
      [name]: type === 'checkbox' ? checked : value,
    }));
  }

  function startEdit(book) {
    setEditingId(book.id);
    setError('');
    setForm({
      title: book.title ?? '',
      author: book.author ?? '',
      year: book.year === null || book.year === undefined ? '' : String(book.year),
      read: Boolean(book.read),
    });
  }

  function cancelEdit() {
    setEditingId(null);
    setForm(EMPTY_FORM);
  }

  async function handleSubmit(event) {
    event.preventDefault();

    const title = form.title.trim();
    const author = form.author.trim();

    if (!title || !author) {
      setError('Title and author are required.');
      return;
    }

    const payload = {
      title,
      author,
      year: String(form.year).trim() === '' ? null : Number(form.year),
      read: Boolean(form.read),
    };

    try {
      setError('');
      const url = editingId === null ? '/api/books' : `/api/books/${editingId}`;
      const res = await fetch(url, {
        method: editingId === null ? 'POST' : 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });
      const saved = await readResponse(res);

      if (editingId === null) {
        setBooks((prev) => [...prev, saved]);
      } else {
        setBooks((prev) => prev.map((b) => (b.id === saved.id ? saved : b)));
      }
      cancelEdit();
    } catch (err) {
      setError(err.message);
    }
  }

  async function toggleRead(book) {
    try {
      setError('');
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
      const saved = await readResponse(res);
      setBooks((prev) => prev.map((b) => (b.id === saved.id ? saved : b)));
    } catch (err) {
      setError(err.message);
    }
  }

  async function handleDelete(book) {
    try {
      setError('');
      const res = await fetch(`/api/books/${book.id}`, { method: 'DELETE' });
      await readResponse(res);
      setBooks((prev) => prev.filter((b) => b.id !== book.id));
      if (editingId === book.id) cancelEdit();
    } catch (err) {
      setError(err.message);
    }
  }

  return (
    <div className="container">
      <h1>Books</h1>

      <form className="book-form" onSubmit={handleSubmit} data-testid="book-form">
        <h2>{editingId === null ? 'Add a book' : `Edit book #${editingId}`}</h2>

        <label>
          Title
          <input
            id="title"
            name="title"
            type="text"
            value={form.title}
            onChange={handleChange}
            placeholder="Title"
            aria-label="Title"
            autoComplete="off"
          />
        </label>

        <label>
          Author
          <input
            id="author"
            name="author"
            type="text"
            value={form.author}
            onChange={handleChange}
            placeholder="Author"
            aria-label="Author"
            autoComplete="off"
          />
        </label>

        <label>
          Year
          <input
            id="year"
            name="year"
            type="number"
            value={form.year}
            onChange={handleChange}
            placeholder="Year"
            aria-label="Year"
          />
        </label>

        <label className="checkbox" htmlFor="read">
          <input
            id="read"
            name="read"
            type="checkbox"
            checked={form.read}
            onChange={handleChange}
            aria-label="Read"
          />
          <span>Read</span>
        </label>

        <div className="form-actions">
          <button type="submit" data-testid="save-book">
            {editingId === null ? 'Add book' : 'Save changes'}
          </button>
          {editingId !== null && (
            <button type="button" onClick={cancelEdit} data-testid="cancel-edit">
              Cancel
            </button>
          )}
        </div>
      </form>

      {error && (
        <div className="error" role="alert">
          {error}
        </div>
      )}

      {loading ? (
        <p>Loading books…</p>
      ) : (
        <table data-testid="books-table">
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
                <tr key={book.id} data-testid="book-row" data-id={book.id}>
                  <td>{book.id}</td>
                  <td>{book.title}</td>
                  <td>{book.author}</td>
                  <td>{book.year === null || book.year === undefined ? '' : book.year}</td>
                  <td>
                    <input
                      type="checkbox"
                      checked={Boolean(book.read)}
                      onChange={() => toggleRead(book)}
                      aria-label={`Mark "${book.title}" as read`}
                      data-testid="read-toggle"
                    />
                  </td>
                  <td className="actions">
                    <button
                      type="button"
                      onClick={() => startEdit(book)}
                      data-testid="edit-book"
                    >
                      Edit
                    </button>{' '}
                    <button
                      type="button"
                      onClick={() => handleDelete(book)}
                      data-testid="delete-book"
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

### README.md
```markdown
# Books CRUD App

A small full-stack app that manages a single `books` table.

- **Backend:** Node.js REST API using the built-in `node:sqlite` module (no native dependencies). Data is stored in `server/data.db`.
- **Frontend:** React app built with Vite. The dev server proxies `/api` to the backend.

## Requirements

- Node.js 26 (any version >= 22.5 with the built-in `node:sqlite` module works).

## Run the backend

```bash
cd server
npm install
npm start
```

The API starts on **http://localhost:3001** by default. Use a different port with the `PORT` environment variable, e.g. `PORT=4000 npm start`.

### API endpoints

| Method | Path             | Description                              |
| ------ | ---------------- | ---------------------------------------- |
| GET    | /api/books       | List all books                           |
| GET    | /api/books/:id   | Get one book                             |
| POST   | /api/books       | Create a book (title, author required)   |
| PUT    | /api/books/:id   | Update a book (title, author required)   |
| DELETE | /api/books/:id   | Delete a book                            |

POST/PUT with a missing or empty `title` or `author` returns `400`. An unknown id returns `404`.

## Run the frontend

In a second terminal:

```bash
cd client
npm install
npm run dev
```

Open the URL shown by Vite (default **http://localhost:5173**). The dev server proxies `/api` requests to `http://localhost:3001`.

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