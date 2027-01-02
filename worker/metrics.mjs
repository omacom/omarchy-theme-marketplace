const THEME_SLUG_RE = /^[a-z0-9_][a-z0-9._+-]{0,127}$/;
const THEME_INSTALL_RE = /^\/v1\/themes\/([a-z0-9_][a-z0-9._+-]*)\.json$/;
const CRAWLER_UA_RE = /bot|crawler|spider|facebookexternalhit|slackbot|twitterbot|discordbot|whatsapp|telegrambot|bingpreview/i;
const MAX_SEEN_KEYS = 50_000;
const DAY_MS = 86_400_000;

/**
 * Validate a theme slug before accepting or storing it in metrics.
 * @param {string} slug
 * @returns {boolean}
 */
export function isValidThemeSlug(slug) {
  return THEME_SLUG_RE.test(slug) && !slug.includes("..");
}

/**
 * Extract the theme slug from a live `GET /v1/themes/<slug>.json` install request,
 * skipping known crawlers/preview bots.
 * @param {Request} request
 * @returns {string | null}
 */
export function parseThemeInstallSlug(request) {
  if (request.method !== "GET") return null;
  const { pathname } = new URL(request.url);
  const match = THEME_INSTALL_RE.exec(pathname);
  if (!match || !match[1] || !isValidThemeSlug(match[1])) return null;
  const ua = request.headers.get("user-agent") || "";
  if (CRAWLER_UA_RE.test(ua)) return null;
  return match[1];
}

/**
 * Whether this request asks for the public install/trending metrics JSON feed.
 * @param {Request} request
 * @returns {boolean}
 */
export function isMetricsEndpoint(request) {
  if (request.method !== "GET") return false;
  return new URL(request.url).pathname === "/api/metrics.json";
}

/** @param {Date} date */
function utcDay(date) {
  return date.toISOString().slice(0, 10);
}

/**
 * @param {Date} now
 * @param {number} daysAgo
 */
function dayOffset(now, daysAgo) {
  return utcDay(new Date(now.getTime() - daysAgo * DAY_MS));
}

/**
 * @param {string} value
 * @returns {Promise<string>}
 */
async function sha256Hex(value) {
  const bytes = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

/**
 * @typedef {{
 *   exec(query: string, ...bindings: unknown[]): { toArray(): Record<string, unknown>[] };
 * }} SqlStorageLike
 */

export class MetricsStore {
  /** @type {SqlStorageLike} */
  sql;
  /** @type {string} */
  salt;
  /** @type {string} */
  seenDay = "";
  /** @type {Set<string>} */
  seen = new Set();
  /** @type {string} */
  lastPrunedDay = "";
  initialized = false;

  /**
   * @param {{ sql: SqlStorageLike; salt?: string }} options
   */
  constructor({ sql, salt }) {
    this.sql = sql;
    this.salt = salt ?? crypto.randomUUID();
  }

  init() {
    if (this.initialized) return;
    this.sql.exec(
      "CREATE TABLE IF NOT EXISTS daily_installs (day TEXT NOT NULL, slug TEXT NOT NULL, count INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (day, slug))",
    );
    this.sql.exec(
      "CREATE TABLE IF NOT EXISTS total_installs (slug TEXT PRIMARY KEY, count INTEGER NOT NULL DEFAULT 0)",
    );
    // Every day's installs across all themes, kept for good: daily_installs is pruned. The first
    // run fills it from the days recorded before this table existed.
    this.sql.exec(
      "CREATE TABLE IF NOT EXISTS daily_totals (day TEXT PRIMARY KEY, count INTEGER NOT NULL DEFAULT 0)",
    );
    this.sql.exec(
      "INSERT OR IGNORE INTO daily_totals (day, count) SELECT day, SUM(count) FROM daily_installs GROUP BY day",
    );
    this.initialized = true;
  }

  /**
   * Record one install of `slug` from `ip`, deduplicated per (IP, slug, UTC day) in memory
   * using a daily rotating salt so no raw IP is ever persisted.
   * @param {string} slug
   * @param {string} ip
   * @param {Date} [now]
   * @returns {Promise<boolean>}
   */
  async record(slug, ip, now = new Date()) {
    if (!isValidThemeSlug(slug)) return false;
    this.init();
    const day = utcDay(now);
    if (day !== this.seenDay) {
      this.seenDay = day;
      this.seen.clear();
      this.salt = crypto.randomUUID();
    }

    const salt = this.salt;
    const key = await sha256Hex(`${salt}:${day}:${slug}:${ip || "unknown"}`);
    if (day === this.seenDay) {
      if (this.seen.has(key)) return false;
      if (this.seen.size >= MAX_SEEN_KEYS) this.seen.clear();
      this.seen.add(key);
    }

    this.sql.exec(
      "INSERT INTO daily_installs (day, slug, count) VALUES (?, ?, 1) ON CONFLICT(day, slug) DO UPDATE SET count = count + 1",
      day,
      slug,
    );
    this.sql.exec(
      "INSERT INTO total_installs (slug, count) VALUES (?, 1) ON CONFLICT(slug) DO UPDATE SET count = count + 1",
      slug,
    );
    this.sql.exec(
      "INSERT INTO daily_totals (day, count) VALUES (?, 1) ON CONFLICT(day) DO UPDATE SET count = count + 1",
      day,
    );

    if (this.lastPrunedDay !== day) {
      this.lastPrunedDay = day;
      this.sql.exec("DELETE FROM daily_installs WHERE day < ?", dayOffset(now, 45));
    }
    return true;
  }

  /**
   * Return `{ generated_at, themes: { [slug]: { total, week, month } }, days: { [day]: installs } }`.
   * `days` has every UTC day with an install, oldest first.
   * @param {Date} [now]
   */
  snapshot(now = new Date()) {
    this.init();
    const weekCutoff = dayOffset(now, 6);
    const monthCutoff = dayOffset(now, 29);

    /** @type {Record<string, { total: number; week: number; month: number }>} */
    const themes = {};

    for (const row of this.sql.exec("SELECT slug, count FROM total_installs WHERE count > 0").toArray()) {
      const slug = String(row.slug);
      themes[slug] = { total: Number(row.count), week: 0, month: 0 };
    }

    for (const row of this.sql.exec(
      "SELECT day, slug, count FROM daily_installs WHERE day >= ?",
      monthCutoff,
    ).toArray()) {
      const slug = String(row.slug);
      const day = String(row.day);
      const count = Number(row.count);
      const entry = themes[slug] ?? (themes[slug] = { total: 0, week: 0, month: 0 });
      entry.month += count;
      if (day >= weekCutoff) entry.week += count;
    }

    for (const slug of Object.keys(themes)) {
      if (!themes[slug] || themes[slug].total <= 0) delete themes[slug];
    }

    /** @type {Record<string, number>} */
    const days = {};
    for (const row of this.sql.exec("SELECT day, count FROM daily_totals ORDER BY day").toArray()) {
      days[String(row.day)] = Number(row.count);
    }

    return {
      generated_at: now.toISOString(),
      themes,
      days,
    };
  }
}
