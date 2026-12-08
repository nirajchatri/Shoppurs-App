const { pool: db } = require('../config/database');
const { removeLeadsAlreadyCustomers } = require('../utils/leadCleanup');

const listCustomerLeads = async (req, res, searchOnly = false) => {
  try {
    await removeLeadsAlreadyCustomers(db.promise());

    const {
      page = 1,
      limit = 10,
      type,
      status,
      city,
      state,
      search,
      query
    } = req.query;

    const currentPage = parseInt(page, 10) || 1;
    const pageLimit = parseInt(limit, 10) || 10;
    const offset = (currentPage - 1) * pageLimit;
    const searchTerm = (searchOnly ? (query || search) : search) || '';

    const where = [
      "(CUSTLD_DEL_STATUS IS NULL OR CUSTLD_DEL_STATUS NOT IN ('Y', 'deleted', 'inactive'))",
      `CAST(CUSTLD_MOBILE_NO AS CHAR) NOT IN (
         SELECT CAST(MOBILE AS CHAR) FROM user_info WHERE MOBILE IS NOT NULL
       )`
    ];
    const params = [];

    if (type) {
      where.push('CUSTLD_TYPE = ?');
      params.push(type);
    }
    if (status) {
      const normalizedStatus = String(status).toLowerCase();
      if (normalizedStatus === 'active') {
        where.push("(CUSTLD_DEL_STATUS IS NULL OR CUSTLD_DEL_STATUS IN ('N', 'active', '0', 'A'))");
      } else if (normalizedStatus === 'inactive') {
        where.push("CUSTLD_DEL_STATUS IN ('Y', 'inactive', 'deleted', '1')");
      } else {
        where.push('CUSTLD_DEL_STATUS = ?');
        params.push(status);
      }
    }
    if (city) {
      where.push('CUSTLD_CITY = ?');
      params.push(city);
    }
    if (state) {
      where.push('CUSTLD_STATE = ?');
      params.push(state);
    }
    if (searchTerm) {
      where.push('(CUSTLD_NAME LIKE ? OR CUSTLD_SHOP_NAME LIKE ? OR CUSTLD_MOBILE_NO LIKE ? OR CUSTLD_CITY LIKE ?)');
      const like = `%${searchTerm}%`;
      params.push(like, like, like, like);
    }

    const whereSql = where.join(' AND ');
    const [leads] = await db.promise().query(
      `SELECT * FROM cust_lead WHERE ${whereSql} ORDER BY CREATED_DATE DESC LIMIT ? OFFSET ?`,
      [...params, pageLimit, offset]
    );
    const [countResult] = await db.promise().query(
      `SELECT COUNT(*) as total FROM cust_lead WHERE ${whereSql}`,
      params
    );

    const total = countResult[0].total;
    const totalPages = Math.ceil(total / pageLimit) || 1;

    res.json({
      success: true,
      data: {
        leads,
        pagination: {
          currentPage,
          totalPages,
          totalLeads: total,
          limit: pageLimit,
          hasNext: currentPage < totalPages,
          hasPrev: currentPage > 1
        },
        filters: { type: type || null, status: status || null, city: city || null, state: state || null, search: searchTerm || null },
        searchQuery: searchTerm || null
      },
      accessedBy: req.user.USERNAME,
      accessedByRole: req.user.USER_TYPE,
      searchedBy: searchOnly ? req.user.USERNAME : undefined,
      searchedByRole: searchOnly ? req.user.USER_TYPE : undefined
    });
  } catch (error) {
    console.error('Customer leads error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching customer leads',
      error: error.message
    });
  }
};

const getCustomerLeads = (req, res) => listCustomerLeads(req, res, false);
const searchCustomerLeads = (req, res) => listCustomerLeads(req, res, true);

module.exports = {
  getCustomerLeads,
  searchCustomerLeads
};
