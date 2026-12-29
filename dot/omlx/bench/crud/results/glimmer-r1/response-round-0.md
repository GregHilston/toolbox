### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "description": "REST API for managing books, backed by SQLite",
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
import http from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { DatabaseSync } from "node:sqlite";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = Number(process.env.PORT) || 3001;
const DB_PATH = path.join(__dirname, "data.db");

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
    read: Boolean(row.read),
  };
}

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    "Content-Type": "application/json",
    "Content-Length": Buffer.byteLength(body),
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on("data", (chunk) => chunks.push(chunk));
    req.on("end", () => {
      if (chunks.length === 0) {
        resolve({});
        return;
      }
      const raw = Buffer.concat(chunks).toString("utf8");
      if (!raw.trim()) {
        resolve({});
        return;
      }
      try {
        resolve(JSON.parse(raw));
      } catch {
        reject(new Error("Invalid JSON"));
      }
    });
    req.on("error", reject);
  });
}

const INVALID = Symbol("invalid");

function parseYear(value) {
  if (value === undefined || value === null || value === "") return null;
  if (typeof value === "number" && Number.isInteger(value)) return value;
  if (typeof value === "string") {
    const trimmed = value.trim();
    if (trimmed === "") return null;
    if (/^-?\d+$/.test(trimmed)) return Number.parseInt(trimmed, 10);
  }
  return INVALID;
}

function parseRead(value) {
  if (value === undefined || value === null) return undefined;
  if (typeof value === "boolean") return value;
  if (typeof value === "number") {
    if (value === 1) return true;
    if (value === 0) return false;
    return INVALID;
  }
  if (typeof value === "string") {
    const lowered = value.trim().toLowerCase();
    if (lowered === "true" || lowered === "1") return true;
    if (lowered === "false" || lowered === "0" || lowered === "") return false;
  }
  return INVALID;
}

function validateTitleAuthor(body) {
  if (!body || typeof body !== "object") return null;
  const title = typeof body.title === "string" ? body.title.trim() : "";
  const author = typeof body.author === "string" ? body.author.trim() : "";
  if (!title || !author) return null;
  return { title, author };
}

function parseId(param) {
  if (!/^\d+$/.test(param)) return null;
  return Number.parseInt(param, 10);
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://${req.headers.host || "localhost"}`);
    let pathname = url.pathname;
    if (pathname.length > 1 && pathname.endsWith("/")) {
      pathname = pathname.slice(0, -1);
    }
    const method = req.method || "GET";

    if (pathname === "/" && method === "GET") {
      return sendJson(res, 200, { status: "ok" });
    }

    if (pathname === "/api/books" && method === "GET") {
      const rows = db.prepare("SELECT * FROM books ORDER BY id ASC").all();
      return sendJson(res, 200, rows.map(rowToBook));
    }

    if (pathname === "/api/books" && method === "POST") {
      let body;
      try {
        body = await readBody(req);
      } catch {
        return sendJson(res, 400, { error: "Invalid JSON body" });
      }
      const validated = validateTitleAuthor(body);
      if (!validated) {
        return sendJson(res, 400, {
          error: "title and author are required and must not be empty",
        });
      }
      const year = parseYear(body.year);
      if (year === INVALID) {
        return sendJson(res, 400, { error: "year must be an integer" });
      }
      const parsedRead = parseRead(body.read);
      if (parsedRead === INVALID) {
        return sendJson(res, 400, { error: "read must be a boolean" });
      }
      const readValue = parsedRead === undefined ? false : parsedRead;
      const info = db
        .prepare(
          "INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)"
        )
        .run(validated.title, validated.author, year, readValue ? 1 : 0);
      const row = db
        .prepare("SELECT * FROM books WHERE id = ?")
        .get(Number(info.lastInsertRowid));
      return sendJson(res, 201, rowToBook(row));
    }

    const match = pathname.match(/^\/api\/books\/([^/]+)$/);
    if (match) {
      const id = parseId(match[1]);
      if (id === null) {
        return sendJson(res, 404, { error: "Book not found" });
      }

      if (method === "GET") {
        const row = db.prepare("SELECT * FROM books WHERE id = ?").get(id);
        if (!row) return sendJson(res, 404, { error: "Book not found" });
        return sendJson(res, 200, rowToBook(row));
      }

      if (method === "PUT") {
        const existing = db.prepare("SELECT * FROM books WHERE id = ?").get(id);
        if (!existing) return sendJson(res, 404, { error: "Book not found" });

        let body;
        try {
          body = await readBody(req);
        } catch {
          return sendJson(res, 400, { error: "Invalid JSON body" });
        }
        const validated = validateTitleAuthor(body);
        if (!validated) {
          return sendJson(res, 400, {
            error: "title and author are required and must not be empty",
          });
        }

        let year = existing.year;
        if (Object.prototype.hasOwnProperty.call(body, "year")) {
          const parsedYear = parseYear(body.year);
          if (parsedYear === INVALID) {
            return sendJson(res, 400, { error: "year must be an integer" });
          }
          year = parsedYear;
        }

        let readValue = Boolean(existing.read);
        if (Object.prototype.hasOwnProperty.call(body, "read")) {
          const parsedRead = parseRead(body.read);
          if (parsedRead === INVALID) {
            return sendJson(res, 400, { error: "read must be a boolean" });
          }
          if (parsedRead !== undefined) readValue = parsedRead;
        }

        db.prepare(
          "UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?"
        ).run(validated.title, validated.author, year, readValue ? 1 : 0, id);
        const row = db.prepare("SELECT * FROM books WHERE id = ?").get(id);
        return sendJson(res, 200, rowToBook(row));
      }

      if (method === "DELETE") {
        const existing = db.prepare("SELECT * FROM books WHERE id = ?").get(id);
        if (!existing) return sendJson(res, 404, { error: "Book not found" });
        db.prepare("DELETE FROM books WHERE id = ?").run(id);
        return sendJson(res, 200, { success: true, id });
      }

      return sendJson(res, 404, { error: "Not found" });
    }

    return sendJson(res, 404, { error: "Not found" });
  } catch (err) {
    console.error(err);
    return sendJson(res, 500, { error: "Internal server error" });
  }
});

server.listen(PORT, () => {
  console.log(`Books API listening on http://localhost:${PORT}`);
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
    "@vitejs/plugin-react": "^4.3.4",
    "vite": "^6.3.5"
  }
}
```

### client/vite.config.js
```js
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    proxy: {
      "/api": "http://localhost:3001",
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
import React from "react";
import { createRoot } from "react-dom/client";
import App from "./App.jsx";
import "./index.css";

createRoot(document.getElementById("root")).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
```

### client/src/App.jsx
```jsx
import { useEffect, useState } from "react";

const emptyForm = { title: "", author: "", year: "", read: false };

export default function App() {
  const [books, setBooks] = useState([]);
  const [form, setForm] = useState(emptyForm);
  const [editingId, setEditingId] = useState(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);

  async function fetchBooks() {
    try {
      const res = await fetch("/api/books");
      if (!res.ok) throw new Error(`Failed to load books (${res.status})`);
      const data = await res.json();
      setBooks(Array.isArray(data) ? data : []);
    } catch (err) {
      setError(err.message);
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
      [name]: type === "checkbox" ? checked : value,
    }));
  }

  function resetForm() {
    setForm(emptyForm);
    setEditingId(null);
  }

  async function handleSubmit(e) {
    e.preventDefault();
    setError("");
    const payload = {
      title: form.title.trim(),
      author: form.author.trim(),
      year: form.year === "" ? null : Number(form.year),
      read: Boolean(form.read),
    };
    if (!payload.title || !payload.author) {
      setError("Title and author are required.");
      return;
    }
    try {
      const url = editingId ? `/api/books/${editingId}` : "/api/books";
      const res = await fetch(url, {
        method: editingId ? "PUT" : "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || `Request failed (${res.status})`);
      }
      await fetchBooks();
      resetForm();
    } catch (err) {
      setError(err.message);
    }
  }

  function startEdit(book) {
    setEditingId(book.id);
    setForm({
      title: book.title || "",
      author: book.author || "",
      year: book.year === null || book.year === undefined ? "" : String(book.year),
      read: Boolean(book.read),
    });
    setError("");
  }

  async function toggleRead(book) {
    setError("");
    try {
      const res = await fetch(`/api/books/${book.id}`, {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          title: book.title,
          author: book.author,
          year: book.year === undefined ? null : book.year,
          read: !book.read,
        }),
      });
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || `Request failed (${res.status})`);
      }
      await fetchBooks();
    } catch (err) {
      setError(err.message);
    }
  }

  async function deleteBook(id) {
    setError("");
    try {
      const res = await fetch(`/api/books/${id}`, { method: "DELETE" });
      if (!res.ok && res.status !== 204) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || `Request failed (${res.status})`);
      }
      if (editingId === id) resetForm();
      await fetchBooks();
    } catch (err) {
      setError(err.message);
    }
  }

  return (
    <main className="container">
      <h1>Books</h1>

      <form onSubmit={handleSubmit} className="book-form">
        <h2>{editingId ? "Edit Book" : "Add a Book"}</h2>
        <label>
          Title
          <input
            name="title"
            value={form.title}
            onChange={handleChange}
            required
          />
        </label>
        <label>
          Author
          <input
            name="author"
            value={form.author}
            onChange={handleChange}
            required
          />
        </label>
        <label>
          Year
          <input
            name="year"
            type="number"
            value={form.year}
            onChange={handleChange}
            placeholder="Optional"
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
          <button type="submit">{editingId ? "Save Changes" : "Add Book"}</button>
          {editingId && (
            <button type="button" onClick={resetForm}>
              Cancel
            </button>
          )}
        </div>
      </form>

      {error && <p className="error">{error}</p>}
      {loading ? (
        <p>Loading...</p>
      ) : books.length === 0 ? (
        <p>No books yet. Add one above.</p>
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
                <td>{book.year === null || book.year === undefined ? "" : book.year}</td>
                <td>{book.read ? "Yes" : "No"}</td>
                <td>
                  <button type="button" onClick={() => toggleRead(book)}>
                    {book.read ? "Mark Unread" : "Mark Read"}
                  </button>{" "}
                  <button type="button" onClick={() => startEdit(book)}>
                    Edit
                  </button>{" "}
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
  font-family: system-ui, -apple-system, "Segoe UI", sans-serif;
  background: #f7f7f7;
  color: #222;
}

.container {
  max-width: 900px;
  margin: 2rem auto;
  padding: 0 1rem;
}

.book-form {
  display: grid;
  gap: 0.75rem;
  background: #fff;
  border: 1px solid #ddd;
  border-radius: 8px;
  padding: 1rem;
  margin-bottom: 1.5rem;
}

.book-form label {
  display: grid;
  gap: 0.25rem;
  font-weight: 600;
}

.book-form input:not([type="checkbox"]) {
  padding: 0.5rem;
  border: 1px solid #ccc;
  border-radius: 4px;
}

.book-form label.checkbox {
  display: flex;
  align-items: center;
  gap: 0.5rem;
}

.form-actions {
  display: flex;
  gap: 0.5rem;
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

.error {
  color: #b00020;
  font-weight: 600;
}

table {
  width: 100%;
  border-collapse: collapse;
  background: #fff;
}

th,
td {
  border: 1px solid #ddd;
  padding: 0.6rem;
  text-align: left;
}

th {
  background: #eee;
}
```

### README.md
```markdown
# Books CRUD App

A small full-stack CRUD web app for managing a `books` table.

- **Backend:** Node.js REST API in `server/`, using SQLite (stored in `server/data.db`).
- **Frontend:** React app built with Vite in `client/`.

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

Open the URL printed by Vite (usually http://localhost:5173). The Vite dev server proxies `/api` requests to `http://localhost:3001`.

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
