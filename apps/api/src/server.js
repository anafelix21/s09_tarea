import express from 'express';
import pg from 'pg';

// Connection settings come from a ConfigMap (host, port, name) and a Secret (user, password).
const pool = new pg.Pool({
  host: process.env.DB_HOST,
  port: Number(process.env.DB_PORT ?? 5432),
  database: process.env.DB_NAME,
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  max: Number(process.env.DB_POOL_MAX ?? 10),
  connectionTimeoutMillis: 2000,
});
// Without this handler a dropped idle connection (e.g. the db pod restarts) would kill the process.
pool.on('error', (err) => console.error(JSON.stringify({ level: 'error', msg: 'idle db client', err: err.message })));

const VERSION = process.env.APP_VERSION ?? 'dev';
let migrated = false;

async function migrate() {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    // Replicas start at the same time: the lock lets only one create and seed the table.
    await client.query('SELECT pg_advisory_xact_lock(7)');
    await client.query(`CREATE TABLE IF NOT EXISTS products (
      id SERIAL PRIMARY KEY,
      name TEXT NOT NULL,
      price NUMERIC(10,2) NOT NULL CHECK (price >= 0),
      created_at TIMESTAMPTZ NOT NULL DEFAULT now()
    )`);
    await client.query(`INSERT INTO products (name, price)
      SELECT * FROM (VALUES ('Chompa de alpaca', 189.90), ('Cafe de Chanchamayo', 32.50)) AS seed
      WHERE NOT EXISTS (SELECT 1 FROM products)`);
    await client.query('COMMIT');
    migrated = true;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
}

async function migrateWithRetry() {
  while (!migrated) {
    try {
      await migrate();
      console.log(JSON.stringify({ level: 'info', msg: 'database ready' }));
    } catch (err) {
      console.error(JSON.stringify({ level: 'warn', msg: 'database not ready', err: err.message }));
      await new Promise((r) => setTimeout(r, 2000));
    }
  }
}

const app = express();
app.use(express.json({ limit: '10kb' }));
app.use((req, res, next) => {
  const start = process.hrtime.bigint();
  res.on('finish', () => {
    if (!req.path.startsWith('/api')) return; // keep probe noise out of the logs
    const ms = Number(process.hrtime.bigint() - start) / 1e6;
    console.log(JSON.stringify({ level: 'info', method: req.method, path: req.path, status: res.statusCode, ms: +ms.toFixed(1) }));
  });
  next();
});

// Liveness: only the process. It must not depend on the database.
app.get('/healthz', (_req, res) => res.json({ status: 'ok' }));

// Readiness: can this pod serve traffic right now?
app.get('/readyz', async (_req, res) => {
  try {
    if (!migrated) throw new Error('migration pending');
    await pool.query('SELECT 1');
    res.json({ status: 'ready' });
  } catch (err) {
    res.status(503).json({ status: 'not ready', reason: err.message });
  }
});

app.get('/api/products', async (_req, res) => {
  const { rows } = await pool.query('SELECT id, name, price::float, created_at FROM products ORDER BY id DESC LIMIT 100');
  res.json({ version: VERSION, items: rows });
});

app.post('/api/products', async (req, res) => {
  const name = typeof req.body?.name === 'string' ? req.body.name.trim() : '';
  const price = req.body?.price;
  if (!name || name.length > 120 || typeof price !== 'number' || !(price >= 0 && price < 1e8)) {
    return res.status(400).json({ error: 'name (string) and price (number >= 0) are required' });
  }
  const { rows } = await pool.query(
    'INSERT INTO products (name, price) VALUES ($1, $2) RETURNING id, name, price::float, created_at',
    [name, price],
  );
  res.status(201).json(rows[0]);
});

app.use((err, _req, res, _next) => {
  const status = err.status ?? 500;
  console.error(JSON.stringify({ level: 'error', msg: err.message }));
  res.status(status).json({ error: status < 500 ? err.message : 'internal error' });
});

const server = app.listen(Number(process.env.PORT ?? 8080), () => console.log(JSON.stringify({ level: 'info', msg: 'listening' })));
migrateWithRetry();

// Graceful shutdown: finish in-flight requests before exiting.
process.on('SIGTERM', () => {
  server.close(async () => {
    await pool.end().catch(() => {});
    process.exit(0);
  });
  setTimeout(() => process.exit(1), 10000).unref();
});
