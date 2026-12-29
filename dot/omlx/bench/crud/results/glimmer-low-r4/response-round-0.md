### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "description": "REST API for books using Express and Node.js built-in SQLite",
  "type": "commonjs",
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
```js
const express = require("express");
const fs = require("fs");
const path = require("path");
const { DatabaseSync } = require("node:sqlite");

const PORT = process.env.PORT ? Number(process.env.PORT) : 3001;

const app = express();
app.use(express.json());

const dataDir = path.join(__dirname);
const dbPath = path.join(dataDir, "data.db");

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

function rowToBook(row) {
  if (!row) return null;
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    year: row.year === undefined ? null : row.year,
    read: Boolean(row.read),
  };
}

function isMissingOrEmpty(value) {
  return typeof value !== "string" || value.trim() === "";
}

function parseYear(value) {
  if (value === undefined || value === null || value === "") {
    return { valid: true, year: null };
  }
  if (typeof value === "number" && Number.isInteger(value)) {
    return { valid: true, year: value };
  }
  if (typeof value === "string" && /^-?\d+$/.test(value.trim())) {
    return { valid: true, year: parseInt(value.trim(), 10) };
  }
  return { valid: false, year: null };
}

function parseRead(value) {
  if (value === undefined || value === null) return false;
  if (typeof value === "boolean") return value;
  if (value === 1 || value === "1" || value === "true") return true;
  if (value === 0 || value === "0" || value === "false") return false;
  return Boolean(value);
}

app.get("/api/books", (req, res) => {
  try {
    const rows = db.prepare("SELECT id, title, author, year, read FROM books ORDER BY id ASC").all();
    res.json(rows.map(rowToBook));
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: "Internal server error" });
  }
});

app.get("/api/books/:id", (req, res) => {
  try {
    const id = Number(req.params.id);
    if (!Number.isInteger(id)) {
      return res.status(404).json({ error: "Book not found" });
    }
    const row = db.prepare("SELECT id, title, author, year, read FROM books WHERE id = ?").get(id);
    if (!row) {
      return res.status(404).json({ error: "Book not found" });
    }
    res.json(rowToBook(row));
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: "Internal server error" });
  }
});

app.post("/api/books", (req, res) => {
  try {
    const body = req.body || {};
    if (isMissingOrEmpty(body.title) || isMissingOrEmpty(body.author)) {
      return res.status(400).json({ error: "title and author are required" });
    }
    const parsedYear = parseYear(body.year);
    if (!parsedYear.valid) {
      return res.status(400).json({ error: "year must be an integer" });
    }
    const read = parseRead(body.read) ? 1 : 0;
    const result = db
      .prepare("INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)")
      .run(body.title.trim(), body.author.trim(), parsedYear.year, read);
    const row = db.prepare("SELECT id, title, author, year, read FROM books WHERE id = ?").get(Number(result.lastInsertRowid));
    res.status(201).json(rowToBook(row));
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: "Internal server error" });
  }
});

app.put("/api/books/:id", (req, res) => {
  try {
    const id = Number(req.params.id);
    if (!Number.isInteger(id)) {
      return res.status(404).json({ error: "Book not found" });
    }
    const existing = db.prepare("SELECT id, title, author, year, read FROM books WHERE id = ?").get(id);
    if (!existing) {
      return res.status(404).json({ error: "Book not found" });
    }
    const body = req.body || {};
    if (isMissingOrEmpty(body.title) || isMissingOrEmpty(body.author)) {
      return res.status(400).json({ error: "title and author are required" });
    }
    const parsedYear = parseYear(body.year);
    if (!parsedYear.valid) {
      return res.status(400).json({ error: "year must be an integer" });
    }
    const read = parseRead(body.read) ? 1 : 0;
    db.prepare("UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?").run(
      body.title.trim(),
      body.author.trim(),
      parsedYear.year,
      read,
      id
    );
    const row = db.prepare("SELECT id, title, author, year, read FROM books WHERE id = ?").get(id);
    res.json(rowToBook(row));
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: "Internal server error" });
  }
});

app.delete("/api/books/:id", (req, res) => {
  try {
    const id = Number(req.params.id);
    if (!Number.isInteger(id)) {
      return res.status(404).json({ error: "Book not found" });
    }
    const existing = db.prepare("SELECT id FROM books WHERE id = ?").get(id);
    if (!existing) {
      return res.status(404).json({ error: "Book not found" });
    }
    db.prepare("DELETE FROM books WHERE id = ?").run(id);
    res.json({ success: true });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: "Internal server error" });
  }
});

app.use((req, res) => {
  res.status(404).json({ error: "Not found" });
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
    "react": "^18.3.1",
    "react-dom": "^18.3.1"
  },
  "devDependencies": {
    "@vitejs/plugin-react": "^4.3.4",
    "vite": "^5.4.11"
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
    proxy: {
      "/api": "http://localhost:3001",
    },
  },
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
import React from "react";
import ReactDOM from "react-dom/client";
import App from "./App.jsx";
import "./index.css";

ReactDOM.createRoot(document.getElementById("root")).render(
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

  async function loadBooks() {
    try {
      const res = await fetch("/api/books");
      if (!res.ok) throw new Error("Failed to load books");
      const data = await res.json();
      setBooks(data);
    } catch (err) {
      setError(err.message);
    }
  }

  useEffect(() => {
    loadBooks();
  }, []);

  function handleChange(e) {
    const { name, value, type, checked } = e.target;
    setForm((prev) => ({
      ...prev,
      [name]: type === "checkbox" ? checked : value,
    }));
  }

  async function handleSubmit(e) {
    e.preventDefault();
    setError("");
    const payload = {
      title: form.title,
      author: form.author,
      year: form.year === "" ? null : Number(form.year),
      read: Boolean(form.read),
    };
    try {
      let res;
      if (editingId) {
        res = await fetch(`/api/books/${editingId}`, {
          method: "PUT",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
        });
      } else {
        res = await fetch("/api/books", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
        });
      }
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || "Failed to save book");
      }
      setForm(emptyForm);
      setEditingId(null);
      await loadBooks();
    } catch (err) {
      setError(err.message);
    }
  }

  function handleEdit(book) {
    setEditingId(book.id);
    setForm({
      title: book.title || "",
      author: book.author || "",
      year: book.year === null || book.year === undefined ? "" : String(book.year),
      read: Boolean(book.read),
    });
    setError("");
  }

  function handleCancelEdit() {
    setEditingId(null);
    setForm(emptyForm);
  }

  async function handleToggleRead(book) {
    try {
      const res = await fetch(`/api/books/${book.id}`, {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          title: book.title,
          author: book.author,
          year: book.year ?? null,
          read: !book.read,
        }),
      });
      if (!res.ok) throw new Error("Failed to update book");
      await loadBooks();
    } catch (err) {
      setError(err.message);
    }
  }

  async function handleDelete(id) {
    try {
      const res = await fetch(`/api/books/${id}`, { method: "DELETE" });
      if (!res.ok) throw new Error("Failed to delete book");
      if (editingId === id) {
        setEditingId(null);
        setForm(emptyForm);
      }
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
        <h2>{editingId ? "Edit Book" : "Create Book"}</h2>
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
        <button type="submit">{editingId ? "Update" : "Create"}</button>
        {editingId && (
          <button type="button" onClick={handleCancelEdit}>
            Cancel
          </button>
        )}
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
              <td>{book.year ?? ""}</td>
              <td>{book.read ? "Yes" : "No"}</td>
              <td>
                <button type="button" onClick={() => handleEdit(book)}>
                  Edit
                </button>{" "}
                <button type="button" onClick={() => handleToggleRead(book)}>
                  Toggle Read
                </button>{" "}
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
  margin: 0 auto;
}

form {
  display: flex;
  flex-direction: column;
  gap: 0.75rem;
  margin-bottom: 2rem;
  border: 1px solid #ddd;
  padding: 1rem;
  border-radius: 8px;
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

input {
  padding: 0.5rem;
}

button {
  padding: 0.5rem 0.75rem;
  cursor: pointer;
}

table {
  width: 100%;
  border-collapse: collapse;
}

th,
td {
  border: 1px solid #ddd;
  padding: 0.5rem;
  text-align: left;
}

.error {
  color: #b00020;
}
```

### README.md
```md
# Books CRUD App

A small full-stack CRUD web app for managing books.

- Backend: Node.js + Express REST API in `server/`, using Node.js built-in SQLite (`server/data.db`).
- Frontend: React + Vite app in `client/`, proxying `/api` to `http://localhost:3001`.

## Run the backend

```bash
cd server
npm install
npm start
```

The API listens on `PORT` (default `3001`).

## Run the frontend

In a separate terminal:

```bash
cd client
npm install
npm run dev
```

Then open the URL printed by Vite (usually `http://localhost:5173`).

## Build the frontend

```bash
cd client
npm run build
```
```