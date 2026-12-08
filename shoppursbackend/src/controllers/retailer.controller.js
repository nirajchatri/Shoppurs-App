const { pool: db } = require('../config/database');
const {
  publicMediaUrl,
  attachOrderItemTotals,
  ORDER_DETAILS_TOTALS_JOIN,
  orderLineAmountSql,
} = require('../utils/helpers');

const withRetailerMedia = (retailer) => {
  if (!retailer) return retailer;
  return {
    ...retailer,
    RET_PHOTO: publicMediaUrl(retailer.RET_PHOTO, 'retailers/profiles') || retailer.RET_PHOTO,
    RET_OWNER_PHOTO:
      publicMediaUrl(retailer.RET_OWNER_PHOTO, 'retailers/profiles') ||
      retailer.RET_OWNER_PHOTO,
    BARCODE_URL: publicMediaUrl(retailer.BARCODE_URL, 'retailers/qrcode') || retailer.BARCODE_URL,
  };
};

function normalizeMobile(value) {
  const digits = String(value ?? '').replace(/\D/g, '');
  return digits.length > 10 ? digits.slice(-10) : digits;
}

// Match retailer mobile against order customer mobile even if formatting differs.
const MOBILE_MATCH_SQL = `RIGHT(REPLACE(REPLACE(REPLACE(CAST(co.CO_CUST_MOBILE AS CHAR), '+', ''), ' ', ''), '-', ''), 10) = ?`;

async function getRetailerSalesAnalytics(retailerMobile, options = {}) {
  const period = String(options.period || 'all').toLowerCase();
  const startDate = options.startDate;
  const endDate = options.endDate;
  const mobileKey = normalizeMobile(retailerMobile) || String(retailerMobile ?? '');

  let dateClause = '';
  const filterParams = [mobileKey];

  if (period === 'daily') {
    dateClause = 'AND DATE(co.CREATED_DATE) = CURDATE()';
  } else if (period === 'monthly') {
    dateClause =
      'AND YEAR(co.CREATED_DATE) = YEAR(CURDATE()) AND MONTH(co.CREATED_DATE) = MONTH(CURDATE())';
  } else if (period === 'annual') {
    dateClause = 'AND YEAR(co.CREATED_DATE) = YEAR(CURDATE())';
  } else if (period === 'range') {
    const dateRegex = /^\d{4}-\d{2}-\d{2}$/;
    if (!startDate || !endDate || !dateRegex.test(startDate) || !dateRegex.test(endDate)) {
      const error = new Error('startDate and endDate (YYYY-MM-DD) are required for range filter');
      error.statusCode = 400;
      throw error;
    }
    if (startDate > endDate) {
      const error = new Error('startDate cannot be after endDate');
      error.statusCode = 400;
      throw error;
    }
    dateClause = 'AND DATE(co.CREATED_DATE) BETWEEN ? AND ?';
    filterParams.push(startDate, endDate);
  }
  // period === 'all' (default): no date filter

  const [totalSales] = await db.promise().query(
    `SELECT 
      COUNT(*) as total_orders,
      COALESCE(SUM(cod.calculated_total), 0) as total_sales_amount,
      COALESCE(SUM(cod.total_quantity), 0) as total_items_sold,
      COALESCE(AVG(cod.calculated_total), 0) as average_order_value
    FROM cust_order co
    ${ORDER_DETAILS_TOTALS_JOIN}
    WHERE ${MOBILE_MATCH_SQL}
      AND co.CO_STATUS != 'cancelled'
      ${dateClause}`,
    filterParams
  );

  let chartRows = [];
  let chartMode = 'daily';

  if (period === 'annual') {
    chartMode = 'monthly';
    const [rows] = await db.promise().query(
      `SELECT 
        DATE_FORMAT(co.CREATED_DATE, '%Y-%m') as label,
        COUNT(*) as orders_count,
        COALESCE(SUM(cod.calculated_total), 0) as sales_amount,
        COALESCE(SUM(cod.total_quantity), 0) as items_sold
      FROM cust_order co
      ${ORDER_DETAILS_TOTALS_JOIN}
      WHERE ${MOBILE_MATCH_SQL}
        AND co.CO_STATUS != 'cancelled'
        AND YEAR(co.CREATED_DATE) = YEAR(CURDATE())
      GROUP BY DATE_FORMAT(co.CREATED_DATE, '%Y-%m')
      ORDER BY label ASC`,
      [mobileKey]
    );
    chartRows = rows;
  } else if (period === 'all') {
    chartMode = 'monthly';
    const [rows] = await db.promise().query(
      `SELECT 
        DATE_FORMAT(co.CREATED_DATE, '%Y-%m') as label,
        COUNT(*) as orders_count,
        COALESCE(SUM(cod.calculated_total), 0) as sales_amount,
        COALESCE(SUM(cod.total_quantity), 0) as items_sold
      FROM cust_order co
      ${ORDER_DETAILS_TOTALS_JOIN}
      WHERE ${MOBILE_MATCH_SQL}
        AND co.CO_STATUS != 'cancelled'
        AND co.CREATED_DATE >= DATE_SUB(CURDATE(), INTERVAL 11 MONTH)
      GROUP BY DATE_FORMAT(co.CREATED_DATE, '%Y-%m')
      ORDER BY label ASC`,
      [mobileKey]
    );
    chartRows = rows;
  } else if (period === 'monthly') {
    const [rows] = await db.promise().query(
      `SELECT 
        DATE(co.CREATED_DATE) as label,
        COUNT(*) as orders_count,
        COALESCE(SUM(cod.calculated_total), 0) as sales_amount,
        COALESCE(SUM(cod.total_quantity), 0) as items_sold
      FROM cust_order co
      ${ORDER_DETAILS_TOTALS_JOIN}
      WHERE ${MOBILE_MATCH_SQL}
        AND co.CO_STATUS != 'cancelled'
        AND YEAR(co.CREATED_DATE) = YEAR(CURDATE())
        AND MONTH(co.CREATED_DATE) = MONTH(CURDATE())
      GROUP BY DATE(co.CREATED_DATE)
      ORDER BY label ASC`,
      [mobileKey]
    );
    chartRows = rows;
  } else if (period === 'range') {
    const [rows] = await db.promise().query(
      `SELECT 
        DATE(co.CREATED_DATE) as label,
        COUNT(*) as orders_count,
        COALESCE(SUM(cod.calculated_total), 0) as sales_amount,
        COALESCE(SUM(cod.total_quantity), 0) as items_sold
      FROM cust_order co
      ${ORDER_DETAILS_TOTALS_JOIN}
      WHERE ${MOBILE_MATCH_SQL}
        AND co.CO_STATUS != 'cancelled'
        AND DATE(co.CREATED_DATE) BETWEEN ? AND ?
      GROUP BY DATE(co.CREATED_DATE)
      ORDER BY label ASC`,
      [mobileKey, startDate, endDate]
    );
    chartRows = rows;
  } else {
    // daily: last 7 days trend for chart context
    const [rows] = await db.promise().query(
      `SELECT 
        DATE(co.CREATED_DATE) as label,
        COUNT(*) as orders_count,
        COALESCE(SUM(cod.calculated_total), 0) as sales_amount,
        COALESCE(SUM(cod.total_quantity), 0) as items_sold
      FROM cust_order co
      ${ORDER_DETAILS_TOTALS_JOIN}
      WHERE ${MOBILE_MATCH_SQL}
        AND co.CO_STATUS != 'cancelled'
        AND DATE(co.CREATED_DATE) >= DATE_SUB(CURDATE(), INTERVAL 6 DAY)
      GROUP BY DATE(co.CREATED_DATE)
      ORDER BY label ASC`,
      [mobileKey]
    );
    chartRows = rows;
  }

  const [topProducts] = await db.promise().query(
    `SELECT 
      cod.PROD_NAME as product_name,
      SUM(cod.COD_QTY) as total_quantity,
      SUM(${orderLineAmountSql('cod')}) as total_amount,
      COUNT(DISTINCT co.CO_ID) as order_count
    FROM cust_order co
    JOIN cust_order_details cod ON co.CO_ID = cod.COD_CO_ID
    WHERE ${MOBILE_MATCH_SQL}
      AND co.CO_STATUS != 'cancelled'
      ${dateClause}
    GROUP BY cod.PROD_ID, cod.PROD_NAME
    ORDER BY total_quantity DESC
    LIMIT 10`,
    filterParams
  );

  // Recent delivered orders should not be limited by the analytics period filter
  // (e.g. "daily" = today only), otherwise the list is often empty.
  const [recentOrders] = await db.promise().query(
    `SELECT 
      co.CO_ID as ORDER_ID,
      co.CO_NO as ORDER_NUMBER,
      co.CREATED_DATE,
      co.CO_CUST_NAME as customer_name,
      co.CO_CUST_MOBILE as customer_mobile,
      COALESCE(cod.calculated_total, 0) as ORDER_TOTAL,
      cod.total_quantity,
      co.CO_STATUS as ORDER_STATUS,
      co.CO_PAYMENT_MODE as PAYMENT_METHOD
    FROM cust_order co
    ${ORDER_DETAILS_TOTALS_JOIN}
    WHERE ${MOBILE_MATCH_SQL}
      AND LOWER(TRIM(co.CO_STATUS)) IN ('delivered', 'completed')
    ORDER BY co.CREATED_DATE DESC
    LIMIT 6`,
    [mobileKey]
  );

  const round2 = (value) => Math.round((parseFloat(value) || 0) * 100) / 100;

  const trendPoints = chartRows.map((row) => ({
    label: row.label,
    orders_count: Number(row.orders_count) || 0,
    sales_amount: parseFloat(row.sales_amount) || 0,
    items_sold: Number(row.items_sold) || 0,
  }));

  return {
    filter: {
      period,
      start_date: startDate || null,
      end_date: endDate || null,
      chart_mode: chartMode,
    },
    sales_summary: {
      total_orders: Number(totalSales[0].total_orders) || 0,
      total_sales_amount: round2(totalSales[0].total_sales_amount),
      total_items_sold: Number(totalSales[0].total_items_sold) || 0,
      average_order_value: round2(totalSales[0].average_order_value),
    },
    graph_data: {
      trend: trendPoints,
      // Keep legacy keys for older clients
      daily_sales: chartMode === 'daily'
        ? trendPoints.map((p) => ({
            date: p.label,
            orders_count: p.orders_count,
            sales_amount: p.sales_amount,
            items_sold: p.items_sold,
          }))
        : [],
      monthly_sales: chartMode === 'monthly'
        ? trendPoints.map((p) => ({
            month: p.label,
            orders_count: p.orders_count,
            sales_amount: p.sales_amount,
            items_sold: p.items_sold,
          }))
        : [],
    },
    top_products: topProducts.map((row) => ({
      product_name: row.product_name,
      total_quantity: row.total_quantity,
      total_amount: parseFloat(row.total_amount) || 0,
      order_count: row.order_count,
    })),
    recent_orders: (await attachOrderItemTotals(recentOrders)).map((row) => ({
      order_id: row.ORDER_ID,
      order_number: row.ORDER_NUMBER,
      order_date: row.CREATED_DATE,
      customer_name: row.customer_name,
      customer_mobile: row.customer_mobile,
      total_amount: parseFloat(row.ORDER_TOTAL) || 0,
      total_quantity: row.total_quantity || 0,
      status: row.ORDER_STATUS,
      payment_mode: row.PAYMENT_METHOD,
    })),
  };
}

const getRetailerList = async (req, res) => {
  try {
    const [retailers] = await db.promise().query(`
      SELECT RET_ID, RET_CODE, RET_NAME, RET_SHOP_NAME, RET_MOBILE_NO, 
             RET_ADDRESS, RET_CITY, RET_STATE, RET_PIN_CODE, RET_PHOTO,
             SHOP_OPEN_STATUS
      FROM retailer_info 
      WHERE RET_DEL_STATUS = 'active'
    `);

    res.json({
      success: true,
      data: retailers.map(withRetailerMedia)
    });
  } catch (error) {
    console.error('Error fetching retailer list:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching retailer list',
      error: error.message
    });
  }
};

const getRetailerInfo = async (req, res) => {
  try {
    const { retailerId } = req.params;

    const [retailers] = await db.promise().query(`
      SELECT * FROM retailer_info 
      WHERE RET_ID = ? AND RET_DEL_STATUS = 'active'
    `, [retailerId]);

    if (retailers.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Retailer not found'
      });
    }

    res.json({
      success: true,
      data: withRetailerMedia(retailers[0])
    });
  } catch (error) {
    console.error('Error fetching retailer info:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching retailer info',
      error: error.message
    });
  }
};

const getRetailerByUserMobile = async (req, res) => {
  try {
    const userId = req.user.userId;
    const { lat, long, period = 'daily', startDate, endDate } = req.query;

    // First, get the user's mobile number
    const [users] = await db.promise().query(`
      SELECT MOBILE FROM user_info 
      WHERE USER_ID = ? AND ISACTIVE = 'Y'
    `, [userId]);

    if (users.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'User not found'
      });
    }

    const userMobile = users[0].MOBILE;

    // Then, find the retailer with matching mobile number
    const [retailers] = await db.promise().query(`
      SELECT * FROM retailer_info 
      WHERE RET_MOBILE_NO = ? AND RET_DEL_STATUS = 'active'
    `, [userMobile]);

    if (retailers.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'No retailer found with your mobile number'
      });
    }

    const retailer = retailers[0];
    const retailerMobile = retailer.RET_MOBILE_NO;

    // If lat and long are provided, update them in retailer_info
    if (lat !== undefined && long !== undefined) {
      await db.promise().query(
        'UPDATE retailer_info SET RET_LAT = ?, RET_LONG = ? WHERE RET_ID = ?',
        [lat, long, retailer.RET_ID]
      );
      // Also update the retailer object for response
      retailer.RET_LAT = lat;
      retailer.RET_LONG = long;
    }

    let analytics;
    try {
      analytics = await getRetailerSalesAnalytics(retailerMobile, {
        period,
        startDate,
        endDate,
      });
    } catch (filterError) {
      return res.status(filterError.statusCode || 400).json({
        success: false,
        message: filterError.message,
      });
    }

    res.json({
      success: true,
      data: {
        retailer: withRetailerMedia(retailer),
        ...analytics,
      }
    });
  } catch (error) {
    console.error('Error fetching retailer by user mobile:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching retailer information',
      error: error.message
    });
  }
};

const updateRetailerProfile = async (req, res) => {
  try {
    const userId = req.user.userId;
    const {
      RET_TYPE,
      RET_NAME,
      RET_SHOP_NAME,
      RET_ADDRESS,
      RET_PIN_CODE,
      RET_EMAIL_ID,
      RET_COUNTRY,
      RET_STATE,
      RET_CITY,
      RET_GST_NO,
      RET_LAT,
      RET_LONG,
      SHOP_OPEN_STATUS,
      long, // Optional longitude parameter
      lat   // Optional latitude parameter
    } = req.body;

    // First, get the user's mobile number
    const [users] = await db.promise().query(`
      SELECT MOBILE FROM user_info 
      WHERE USER_ID = ? AND ISACTIVE = 'Y'
    `, [userId]);

    if (users.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'User not found'
      });
    }

    const userMobile = users[0].MOBILE;

    // Check if retailer exists for this user
    const [existingRetailer] = await db.promise().query(`
      SELECT RET_ID FROM retailer_info 
      WHERE RET_MOBILE_NO = ? AND RET_DEL_STATUS = 'active'
    `, [userMobile]);

    if (existingRetailer.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'No retailer profile found for your account'
      });
    }

    const retailerId = existingRetailer[0].RET_ID;

    // Build dynamic update query based on provided fields
    const updateFields = [];
    const updateValues = [];

    if (RET_TYPE !== undefined) {
      updateFields.push('RET_TYPE = ?');
      updateValues.push(RET_TYPE);
    }
    if (RET_NAME !== undefined) {
      updateFields.push('RET_NAME = ?');
      updateValues.push(RET_NAME);
    }
    if (RET_SHOP_NAME !== undefined) {
      updateFields.push('RET_SHOP_NAME = ?');
      updateValues.push(RET_SHOP_NAME);
    }
    if (RET_ADDRESS !== undefined) {
      updateFields.push('RET_ADDRESS = ?');
      updateValues.push(RET_ADDRESS);
    }
    if (RET_PIN_CODE !== undefined) {
      updateFields.push('RET_PIN_CODE = ?');
      updateValues.push(RET_PIN_CODE);
    }
    if (RET_EMAIL_ID !== undefined) {
      updateFields.push('RET_EMAIL_ID = ?');
      updateValues.push(RET_EMAIL_ID);
    }
    
    // Handle profile image upload
    if (req.uploadedFile) {
      updateFields.push('RET_PHOTO = ?');
      updateValues.push(req.uploadedFile.filename);
    }
    
    if (RET_COUNTRY !== undefined) {
      updateFields.push('RET_COUNTRY = ?');
      updateValues.push(RET_COUNTRY);
    }
    if (RET_STATE !== undefined) {
      updateFields.push('RET_STATE = ?');
      updateValues.push(RET_STATE);
    }
    if (RET_CITY !== undefined) {
      updateFields.push('RET_CITY = ?');
      updateValues.push(RET_CITY);
    }
    if (RET_GST_NO !== undefined) {
      updateFields.push('RET_GST_NO = ?');
      updateValues.push(RET_GST_NO);
    }
    // Handle latitude - prioritize 'lat' parameter over 'RET_LAT'
    const latValue = lat !== undefined ? lat : RET_LAT;
    if (latValue !== undefined) {
      updateFields.push('RET_LAT = ?');
      updateValues.push(latValue);
    }
    
    // Handle longitude - prioritize 'long' parameter over 'RET_LONG'
    const longValue = long !== undefined ? long : RET_LONG;
    if (longValue !== undefined) {
      updateFields.push('RET_LONG = ?');
      updateValues.push(longValue);
    }
    if (SHOP_OPEN_STATUS !== undefined) {
      updateFields.push('SHOP_OPEN_STATUS = ?');
      updateValues.push(SHOP_OPEN_STATUS);
    }

    if (updateFields.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'No fields provided for update'
      });
    }

    // Always update UPDATED_DATE and UPDATED_BY
    updateFields.push('UPDATED_DATE = NOW()');
    updateFields.push('UPDATED_BY = ?');
    updateValues.push(userMobile);

    // Add retailer ID for WHERE clause
    updateValues.push(retailerId);

    const updateQuery = `
      UPDATE retailer_info 
      SET ${updateFields.join(', ')}
      WHERE RET_ID = ?
    `;

    await db.promise().query(updateQuery, updateValues);

    // Fetch updated retailer data
    const [updatedRetailer] = await db.promise().query(`
      SELECT * FROM retailer_info 
      WHERE RET_ID = ? AND RET_DEL_STATUS = 'active'
    `, [retailerId]);

    // Add photo URL if photo exists
    const retailerData = updatedRetailer[0];
    if (retailerData.RET_PHOTO) {
      retailerData.RET_PHOTO_URL = publicMediaUrl(retailerData.RET_PHOTO, 'retailers/profiles');
    }

    res.json({
      success: true,
      message: 'Retailer profile updated successfully',
      data: withRetailerMedia(retailerData),
      uploadedFile: req.uploadedFile ? {
        filename: req.uploadedFile.filename,
        url: publicMediaUrl(req.uploadedFile.filename, 'retailers/profiles')
      } : null
    });

  } catch (error) {
    console.error('Error updating retailer profile:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating retailer profile',
      error: error.message
    });
  }
};


const getRetailerByIdAdmin = async (req, res) => {
  try {
    const { retailerId } = req.params;

    const [retailers] = await db.promise().query(`
      SELECT * FROM retailer_info 
      WHERE RET_ID = ? AND RET_DEL_STATUS = 'active'
    `, [retailerId]);


    if (retailers.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'No retailer found with your mobile number'
      });
    }

    const retailer = retailers[0];

    const retailerMobile = retailer.RET_MOBILE_NO;

    const analytics = await getRetailerSalesAnalytics(retailerMobile);

    res.json({
      success: true,
      data: {
        retailer: withRetailerMedia(retailer),
        ...analytics,
      }
    });
  } catch (error) {
    console.error('Error fetching retailer by user mobile:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching retailer information',
      error: error.message
    });
  }
};

const getRetailerOrdersAdmin = async (req, res) => {
  try {
    const { retailerId } = req.params;
    const { query = '', startDate, endDate, status } = req.query;
    const searchTerm = String(query).trim();
    const statusFilter = String(status || '').trim().toLowerCase();

    const [retailers] = await db.promise().query(
      `SELECT * FROM retailer_info WHERE RET_ID = ? AND RET_DEL_STATUS = 'active'`,
      [retailerId]
    );

    if (retailers.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Retailer not found'
      });
    }

    const retailer = retailers[0];
    const retailerMobile = normalizeMobile(retailer.RET_MOBILE_NO) || String(retailer.RET_MOBILE_NO ?? '');

    const filters = [MOBILE_MATCH_SQL];
    const params = [retailerMobile];

    if (searchTerm) {
      filters.push(`(
        co.CO_NO LIKE ? OR
        co.CO_CUST_NAME LIKE ? OR
        co.CO_CUST_MOBILE LIKE ? OR
        co.CO_STATUS LIKE ? OR
        co.CO_PAYMENT_MODE LIKE ?
      )`);
      const pattern = `%${searchTerm}%`;
      params.push(pattern, pattern, pattern, pattern, pattern);
    }

    if (startDate) {
      filters.push('DATE(co.CREATED_DATE) >= ?');
      params.push(startDate);
    }
    if (endDate) {
      filters.push('DATE(co.CREATED_DATE) <= ?');
      params.push(endDate);
    }
    if (statusFilter && statusFilter !== 'all') {
      filters.push('LOWER(co.CO_STATUS) = ?');
      params.push(statusFilter);
    }

    const whereClause = filters.join(' AND ');

    const [totalSales] = await db.promise().query(
      `SELECT 
        COUNT(*) as total_orders,
        COALESCE(SUM(CASE WHEN co.CO_STATUS != 'cancelled' THEN cod.calculated_total ELSE 0 END), 0) as total_sales_amount,
        COALESCE(SUM(CASE WHEN co.CO_STATUS != 'cancelled' THEN cod.total_quantity ELSE 0 END), 0) as total_items_sold,
        COALESCE(AVG(CASE WHEN co.CO_STATUS != 'cancelled' THEN cod.calculated_total END), 0) as average_order_value
       FROM cust_order co
       ${ORDER_DETAILS_TOTALS_JOIN}
       WHERE ${whereClause}`,
      params
    );

    const [orders] = await db.promise().query(
      `SELECT 
        co.CO_ID as ORDER_ID,
        co.CO_NO as ORDER_NUMBER,
        co.CREATED_DATE,
        co.CO_CUST_NAME as customer_name,
        co.CO_CUST_MOBILE as customer_mobile,
        COALESCE(cod.calculated_total, 0) as ORDER_TOTAL,
        cod.total_quantity,
        co.CO_STATUS as ORDER_STATUS,
        co.CO_PAYMENT_MODE as PAYMENT_METHOD
       FROM cust_order co
       ${ORDER_DETAILS_TOTALS_JOIN}
       WHERE ${whereClause}
       ORDER BY co.CREATED_DATE DESC`,
      params
    );

    const ordersWithTotals = await attachOrderItemTotals(orders);

    res.json({
      success: true,
      data: {
        retailer: withRetailerMedia(retailer),
        sales_summary: {
          total_orders: Number(totalSales[0].total_orders) || 0,
          total_sales_amount: Math.round((parseFloat(totalSales[0].total_sales_amount) || 0) * 100) / 100,
          total_items_sold: Number(totalSales[0].total_items_sold) || 0,
          average_order_value: Math.round((parseFloat(totalSales[0].average_order_value) || 0) * 100) / 100
        },
        orders: ordersWithTotals.map(row => ({
          order_id: row.ORDER_ID,
          order_number: row.ORDER_NUMBER,
          order_date: row.CREATED_DATE,
          customer_name: row.customer_name,
          customer_mobile: row.customer_mobile,
          total_amount: parseFloat(row.ORDER_TOTAL) || 0,
          total_quantity: row.total_quantity || 0,
          status: row.ORDER_STATUS,
          payment_mode: row.PAYMENT_METHOD
        }))
      }
    });
  } catch (error) {
    console.error('Error fetching retailer orders:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching retailer orders',
      error: error.message
    });
  }
};

/**
 * Search retailers by code, shop name, or mobile number
 * @param {Object} req - Express request object
 * @param {Object} res - Express response object
 */
const searchRetailers = async (req, res) => {
  try {
    const { query } = req.query;
    
    if (!query) {
      return res.status(400).json({
        success: false,
        message: 'Search query is required'
      });
    }

    const [retailers] = await db.promise().query(`
      SELECT RET_ID, RET_CODE, RET_NAME, RET_SHOP_NAME, RET_MOBILE_NO, RET_PHOTO, RET_ADDRESS, RET_CITY, RET_STATE
      FROM retailer_info 
      WHERE RET_DEL_STATUS = 'active'
      AND (
        RET_CODE LIKE ? OR
        RET_SHOP_NAME LIKE ? OR
        RET_MOBILE_NO LIKE ?
      )
      ORDER BY 
        CASE 
          WHEN RET_SHOP_NAME LIKE ? THEN 1
          WHEN RET_SHOP_NAME LIKE ? THEN 2
          ELSE 3
        END,
        RET_SHOP_NAME ASC
    `, [`%${query}%`, `%${query}%`, `%${query}%`, `${query}%`, `%${query}%`]);

    return res.status(200).json({
      success: true,
      message: 'Retailers fetched successfully',
      data: retailers.map(withRetailerMedia)
    });

  } catch (error) {
    console.error('Error in searchRetailers:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error',
      error: error.message
    });
  }
};

module.exports = {
  getRetailerList,
  getRetailerInfo,
  getRetailerByUserMobile,
  updateRetailerProfile,
  getRetailerByIdAdmin,
  getRetailerOrdersAdmin,
  searchRetailers
}; 