function todayLocalDate(timeZone = 'Asia/Kolkata') {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(new Date());
}

function localizeMediaUrl(text) {
  try {
    const url = new URL(text);
    const host = url.hostname.toLowerCase();
    const path = url.pathname.replace(/\/{2,}/g, '/');
    const rewriteHost = host === 'api.shoppurs.in' || host === 'shoppursshop.onrender.com';
    if (rewriteHost) {
      if (path.startsWith('/uploads/')) return path;
      if (path.startsWith('/assets/')) return `/uploads/${path.substring('/assets/'.length)}`;
    }
    if (url.protocol === 'http:' && !/^(localhost|127\.0\.0\.1|192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.)/.test(host)) {
      url.protocol = 'https:';
      return url.toString();
    }
    return text.replace(/([^:]\/)\/+/g, '$1');
  } catch (_) {
    return text;
  }
}

function publicMediaUrl(value, folder = 'products') {
  if (value == null) return null;
  let text = String(value).trim();
  if (!text) return null;

  const prefix = `/uploads/${folder}/`;
  if (text.startsWith(`${prefix}http`)) {
    text = text.substring(prefix.length);
  }

  if (/^https?:\/\//i.test(text)) {
    return localizeMediaUrl(text);
  }
  if (text.startsWith('/')) {
    return text;
  }
  if (text.startsWith('uploads/')) {
    return `/${text}`;
  }
  if (text.startsWith(`${folder}/`)) {
    return `/uploads/${text}`;
  }
  return `${prefix}${text}`;
}

const STOCK_RESERVED_SINCE = '2026-12-07';

function cartLineTotal(rate, quantity, unitValue) {
  const qty = Number(quantity) || 0;
  const value = Number(unitValue) || 1;
  const unitRate = Number(rate) || 0;
  return unitRate * (value > 0 ? qty / value : qty);
}

/**
 * Resolve the unit value used when the order line was sold.
 * Prefer the value stored on the order line, then rate-matched unit, then unit name.
 */
function orderUnitValueSql(alias = 'cod') {
  return `COALESCE(
    NULLIF(${alias}.PROD_UNIT_VALUE, 0),
    (
      SELECT pu.PU_PROD_UNIT_VALUE
      FROM product_unit pu
      WHERE pu.PU_PROD_ID = ${alias}.PROD_ID
        AND pu.PU_PROD_UNIT = ${alias}.PROD_UNIT
        AND ABS(pu.PU_PROD_RATE - ${alias}.PROD_SP) < 0.0001
      ORDER BY CASE WHEN pu.PU_STATUS = 'A' THEN 0 ELSE 1 END, pu.PU_ID DESC
      LIMIT 1
    ),
    (
      SELECT pu.PU_PROD_UNIT_VALUE
      FROM product_unit pu
      WHERE pu.PU_PROD_ID = ${alias}.PROD_ID
        AND pu.PU_PROD_UNIT = ${alias}.PROD_UNIT
      ORDER BY CASE WHEN pu.PU_STATUS = 'A' THEN 0 ELSE 1 END, pu.PU_ID DESC
      LIMIT 1
    ),
    1
  )`;
}

/** SQL expression matching cartLineTotal() for a cust_order_details alias. */
function orderLineAmountSql(alias = 'cod') {
  return `${alias}.PROD_SP * (
    ${alias}.COD_QTY / (${orderUnitValueSql(alias)})
  )`;
}

/** Aggregated quantity + calculated total per order from line items. */
const ORDER_DETAILS_TOTALS_JOIN = `
  LEFT JOIN (
    SELECT
      cod.COD_CO_ID,
      SUM(cod.COD_QTY) as total_quantity,
      SUM(${orderLineAmountSql('cod').replace(/\s+/g, ' ').trim()}) as calculated_total
    FROM cust_order_details cod
    GROUP BY cod.COD_CO_ID
  ) cod ON co.CO_ID = cod.COD_CO_ID
`;

function sumOrderItemTotals(items) {
  return (items || []).reduce((sum, item) => {
    const line = item?.TOTAL_PRICE != null
      ? Number(item.TOTAL_PRICE)
      : cartLineTotal(item?.UNIT_PRICE ?? item?.PROD_SP, item?.QUANTITY, item?.PU_PROD_UNIT_VALUE);
    return sum + (Number.isFinite(line) ? line : 0);
  }, 0);
}

async function attachOrderItemTotals(orders) {
  const list = Array.isArray(orders) ? orders : [];
  if (list.length === 0) return list;

  const ids = [...new Set(
    list
      .map((order) => order?.ORDER_ID ?? order?.order_id)
      .filter((id) => id != null && id !== '')
      .map((id) => Number(id))
      .filter((id) => Number.isFinite(id))
  )];
  if (ids.length === 0) return list;

  const { pool } = require('../config/database');
  const [items] = await pool.promise().query(
    `SELECT
       cod.COD_CO_ID as ORDER_ID,
       cod.COD_QTY as QUANTITY,
       cod.PROD_SP as UNIT_PRICE,
       ${orderUnitValueSql('cod')} as PU_PROD_UNIT_VALUE
     FROM cust_order_details cod
     WHERE cod.COD_CO_ID IN (${ids.map(() => '?').join(',')})`,
    ids
  );

  const totals = new Map();
  for (const item of items) {
    const id = Number(item.ORDER_ID);
    const line = cartLineTotal(item.UNIT_PRICE, item.QUANTITY, item.PU_PROD_UNIT_VALUE);
    totals.set(id, (totals.get(id) || 0) + (Number.isFinite(line) ? line : 0));
  }

  return list.map((order) => {
    const id = Number(order?.ORDER_ID ?? order?.order_id);
    if (!totals.has(id)) return order;
    const total = totals.get(id);
    const next = { ...order, ORDER_TOTAL: total };
    if (Object.prototype.hasOwnProperty.call(order, 'total_amount')) {
      next.total_amount = total;
    }
    return next;
  });
}

function omitPassword(row) {
  if (!row || typeof row !== 'object') return row;
  const copy = { ...row };
  delete copy.PASSWORD;
  return copy;
}

function auditActor(user, fallback = 'system') {
  const name = user?.USERNAME || user?.username || user?.EMAIL || user?.email || fallback;
  return String(name).slice(0, 20);
}

async function restoreProductStock(connection, orderId, createdDate) {
  if (!orderId || !createdDate) return;
  if (String(createdDate).slice(0, 10) < STOCK_RESERVED_SINCE) return;

  const [items] = await connection.query(
    'SELECT PROD_ID, COD_QTY AS QUANTITY FROM cust_order_details WHERE COD_CO_ID = ?',
    [orderId]
  );

  for (const item of items) {
    const quantity = Number(item.QUANTITY || 0);
    if (!item.PROD_ID || quantity <= 0) continue;
    await connection.query(
      `UPDATE product_master
       SET PROD_QOH = CAST(PROD_QOH AS DECIMAL(10,2)) + ?
       WHERE PROD_ID = ?`,
      [quantity, item.PROD_ID]
    );
  }
}

async function decrementProductStock(connection, items) {
  for (const item of items) {
    const productId = item.PROD_ID;
    const quantity = Number(item.QUANTITY || item.qty || 0);
    if (!productId || quantity <= 0) continue;

    const [result] = await connection.query(
      `UPDATE product_master
       SET PROD_QOH = CAST(PROD_QOH AS DECIMAL(10,2)) - ?
       WHERE PROD_ID = ?
         AND CAST(PROD_QOH AS DECIMAL(10,2)) >= ?`,
      [quantity, productId, quantity]
    );

    if (!result.affectedRows) {
      const error = new Error(`Insufficient stock for product ${item.PROD_NAME || productId}`);
      error.statusCode = 400;
      throw error;
    }
  }
}

function isOnlinePayment(paymentMethod) {
  const method = String(paymentMethod || '').toLowerCase();
  return method === 'online' || method === 'razorpay';
}

function jwtSecret() {
  return process.env.JWT_SECRET || 'your-secret-key';
}

/** Strip EMP- prefix from order numbers (employee tracked via CREATED_BY). */
function sanitizeOrderNumber(coNo) {
  return String(coNo || '').replace(/^EMP-/i, '');
}

/**
 * Ensure store-details columns exist on app_settings.
 * Older production DBs may only have the original settings fields.
 */
async function ensureAppSettingsStoreColumns(db) {
  const columns = [
    ['store_tagline', 'VARCHAR(255) NULL'],
    ['delivering_time', 'VARCHAR(64) NULL'],
    ['show_store_category', 'TINYINT(1) NOT NULL DEFAULT 1'],
    ['show_store_subcategory', 'TINYINT(1) NOT NULL DEFAULT 1'],
    ['show_store_brands', 'TINYINT(1) NOT NULL DEFAULT 1'],
    ['show_store_advertisement', 'TINYINT(1) NOT NULL DEFAULT 1'],
    ['show_store_details', 'TINYINT(1) NOT NULL DEFAULT 1'],
  ];

  for (const [name, definition] of columns) {
    try {
      await db.promise().query(`ALTER TABLE app_settings ADD COLUMN ${name} ${definition}`);
    } catch (error) {
      if (error && (error.errno === 1060 || error.code === 'ER_DUP_FIELDNAME')) {
        continue;
      }
      throw error;
    }
  }
}

module.exports = {
  todayLocalDate,
  publicMediaUrl,
  isOnlinePayment,
  jwtSecret,
  sanitizeOrderNumber,
  ensureAppSettingsStoreColumns,
  decrementProductStock,
  restoreProductStock,
  cartLineTotal,
  orderUnitValueSql,
  orderLineAmountSql,
  ORDER_DETAILS_TOTALS_JOIN,
  sumOrderItemTotals,
  attachOrderItemTotals,
  omitPassword,
  auditActor,
};
