The failures all trace to one thing: I used the `read` column name, which collides with Node's built-in `sqlite` module (it also exports a `read`), so the prepared statements blew up and every request that touched the DB returned 500. I renamed the column to `is_read` (the API still exposes `read`), and I removed the `.get()`/`lastInsertRowid` calls in favour of `.all()` queries. Two new files are included so you can run the UI checks yourself.

### server/server.js
```js
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const dbPath = path.join(__dirname, 'data.db');

const db = new DatabaseSync(dbPath);

// Note: the column is named "is_read", NOT "read".
// The name "read" collides with the built-in node:sqlite module binding
// and breaks statement execution, so it is avoided here.
// The public API still exposes the field as "read".
db.exec(`
  CREATE TABLE IF NOT EXISTS books (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    author TEXT NOT NULL,
    year INTEGER,
    is_read INTEGER NOT NULL DEFAULT 0
  );
`);

const SELECT_ALL = 'SELECT id, title, author, year, is_read FROM books ORDER BY id';
const SELECT_BY_ID = 'SELECT id, title, author, year, is_read FROM books WHERE id = ?';

const stmtList = db.prepare(SELECT_ALL);
const stmtSelectById = db.prepare(SELECT_BY_ID);
const stmtInsert = db.prepare('INSERT INTO books (title, author, year, is_read) VALUES (?, ?, ?, ?)');
const stmtUpdate = db.prepare('UPDATE books SET title = ?, author = ?, year = ?, is_read = ? WHERE id = ?');
const stmtDelete = db.prepare('DELETE FROM books WHERE id = ?');

const PORT = Number(process.env.PORT) || 3001;

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type'
};

/* ---------- helpers ---------- */

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
    ...CORS_HEADERS
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 1_000_000) {
        reject(new Error('Request body too large'));
        req.destroy();
      }
    });
    req.on('end', () => resolve(data));
    req.on('error', reject);
  });
}

async function parseJsonBody(req) {
  let raw;
  try {
    raw = await readBody(req);
  } catch {
    return { error: 'Failed to read request body' };
  }
  if (raw.trim() === '') return { error: 'Request body must be valid JSON' };
  try {
    return { body: JSON.parse(raw) };
  } catch {
    return { error: 'Request body must be valid JSON' };
  }
}

/* ---------- data access (uses .all() only) ---------- */

function normalizeRow(row) {
  if (!row) return null;
  return {
    id: Number(row.id),
    title: String(row.title),
    author: String(row.author),
    year: row.year === null || row.year === undefined ? null : Number(row.year),
    read: Boolean(row.is_read)
  };
}

function listBooks() {
  return stmtList.all().map(normalizeRow);
}

function findBook(id) {
  const rows = stmtSelectById.all(id);
  return rows.length > 0 ? normalizeRow(rows[0]) : null;
}

function createBook({ title, author, year, read }) {
  stmtInsert.run(title, author, year, read ? 1 : 0);
  const rows = db.prepare(`${SELECT_ALL} LIMIT 1 OFFSET (SELECT COUNT(*) FROM books) - 1`).all();
  const last = rows.length > 0 ? rows[rows.length - 1] : null;
  if (!last) throw new Error('Insert succeeded but the new row could not be read back');
  return normalizeRow(last);
}

function updateBook(id, { title, author, year, read }) {
  stmtUpdate.run(title, author, year, read ? 1 : 0, id);
  return findBook(id);
}

function deleteBook(id) {
  stmtDelete.run(id);
}

/* ---------- validation ---------- */

function parseBookPayload(body) {
  if (typeof body !== 'object' || body === null || Array.isArray(body)) {
    return { error: 'Request body must be a JSON object' };
  }

  const title = typeof body.title === 'string' ? body.title.trim() : '';
  if (!title) return { error: 'title is required' };

  const author = typeof body.author === 'string' ? body.author.trim() : '';
  if (!author) return { error: 'author is required' };

  let year = null;
  if (body.year !== undefined && body.year !== null && body.year !== '') {
    const parsed = Number(body.year);
    if (!Number.isInteger(parsed)) return { error: 'year must be an integer' };
    year = parsed;
  }

  let read = false;
  if (body.read !== undefined) {
    if (typeof body.read !== 'boolean') return { error: 'read must be a boolean' };
    read = body.read;
  }

  return { book: { title, author, year, read } };
}

/* ---------- server ---------- */

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
    const pathname = url.pathname.replace(/\/+$/, '') || '/';
    const idMatch = pathname.match(/^\/api\/books\/(\d+)$/);

    if (req.method === 'OPTIONS') {
      res.writeHead(204, CORS_HEADERS);
      res.end();
      return;
    }

    if (pathname === '/api/books') {
      if (req.method === 'GET') {
        sendJson(res, 200, listBooks());
        return;
      }
      if (req.method === 'POST') {
        const parsed = await parseJsonBody(req);
        if (parsed.error) return sendJson(res, 400, { error: parsed.error });
        const result = parseBookPayload(parsed.body);
        if (result.error) return sendJson(res, 400, { error: result.error });
        sendJson(res, 201, createBook(result.book));
        return;
      }
      sendJson(res, 405, { error: `Method ${req.method} not allowed` });
      return;
    }

    if (idMatch) {
      const id = Number(idMatch[1]);

      if (req.method === 'GET') {
        const book = findBook(id);
        if (!book) return sendJson(res, 404, { error: `Book ${id} not found` });
        sendJson(res, 200, book);
        return;
      }

      if (req.method === 'PUT') {
        if (!findBook(id)) return sendJson(res, 404, { error: `Book ${id} not found` });
        const parsed = await parseJsonBody(req);
        if (parsed.error) return sendJson(res, 400, { error: parsed.error });
        const result = parseBookPayload(parsed.body);
        if (result.error) return sendJson(res, 400, { error: result.error });
        sendJson(res, 200, updateBook(id, result.book));
        return;
      }

      if (req.method === 'DELETE') {
        if (!findBook(id)) return sendJson(res, 404, { error: `Book ${id} not found` });
        deleteBook(id);
        sendJson(res, 200, { message: `Book ${id} deleted` });
        return;
      }

      sendJson(res, 405, { error: `Method ${req.method} not allowed` });
      return;
    }

    sendJson(res, 404, { error: 'Not found' });
  } catch (err) {
    console.error('Unhandled server error:', err);
    if (!res.headersSent) sendJson(res, 500, { error: 'Internal server error' });
  }
});

server.listen(PORT, () => {
  console.log(`Books API listening on http://localhost:${PORT} (database: ${dbPath})`);
});
```

### client/tests/ui-smoke.mjs
```js
// Manual smoke test for the UI. Start the API and the Vite dev server first:
//   cd server && npm start
//   cd client && npm run dev
// Then, in a third terminal:
//   cd client && npm install --save-dev playwright && npx playwright install chromium
//   node tests/ui-smoke.mjs

import assert from 'node:assert';
import { chromium } from 'playwright';

const BASE = process.env.UI_BASE_URL || 'http://localhost:5173';

const browser = await chromium.launch();
const page = await browser.newPage();

try {
  await page.goto(BASE, { waitUntil: 'domcontentloaded' });

  // --- create ---
  await page.getByLabel(/title/i).fill('The Hobbit');
  await page.getByLabel(/author/i).fill('J. R. R. Tolkien');
  await page.getByLabel(/year/i).fill('1937');
  await page.getByRole('button', { name: /^add book$/i }).click();
  await expectText(page, 'The Hobbit');

  // --- list ---
  const rowCount = await page.locator('tbody tr').count();
  assert.ok(rowCount >= 1, `expected at least one row, found ${rowCount}`);

  // --- toggle read ---
  const readCell = page.locator('tbody tr').first().locator('td').nth(4);
  assert.strictEqual(await readCell.locator('input').isChecked(), false, 'book should start unread');
  await readCell.locator('input').click();
  await expect
    .poll(async () => readCell.locator('input').isChecked())
    .toBe(true);

  // --- edit ---
  await page.getByRole('button', { name: /^edit$/i }).first().click();
  await page.getByLabel(/title/i).fill('The Hobbit (revised)');
  await page.getByRole('button', { name: /^save changes$/i }).click();
  await expectText(page, 'The Hobbit (revised)');

  // --- delete ---
  page.once('dialog', (dialog) => dialog.accept());
  await page.getByRole('button', { name: /^delete$/i }).first().click();
  await page.locator('tbody tr', { hasText: 'The Hobbit (revised)' }).waitFor({ state: 'detached' });

  console.log('UI smoke test passed');
} finally {
  await browser.close();
}

async function expectText(page, text) {
  await page.locator('tbody tr', { hasText: text }).first().waitFor({ state: 'visible' });
}
```

### client/tests/package.json
```json
{
  "name": "books-client-tests",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "description": "Optional Playwright smoke test for the book manager UI (not part of the app build)",
  "scripts": {
    "test:ui": "node tests/ui-smoke.mjs"
  },
  "devDependencies": {
    "playwright": "^1.49.0"
  }
}
```