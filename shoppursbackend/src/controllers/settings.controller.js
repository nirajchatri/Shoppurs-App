const { pool: db } = require('../config/database');
const { publicMediaUrl, ensureAppSettingsStoreColumns } = require('../utils/helpers');

const withImageUrl = (row, folder, keys) => {
  const raw = keys.map((key) => row[key]).find((value) => value);
  return {
    ...row,
    image_url: publicMediaUrl(raw, folder) || row.image_url || null
  };
};

const getAdvertising = async (req, res) => {
  try {
    const includeHidden = String(req.query.includeHidden || '').toLowerCase() === 'true';
    const [ads] = await db.promise().query(
      includeHidden
        ? 'SELECT * FROM advertising ORDER BY id DESC'
        : 'SELECT * FROM advertising WHERE is_show = 1 ORDER BY id DESC'
    );
    
    res.json({
      success: true,
      data: ads.map((ad) => withImageUrl(ad, 'advertising', ['image_url', 'ADV_IMAGE', 'IMAGE', 'image', 'ADV_IMG']))
    });
  } catch (error) {
    console.error('Error fetching advertising:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching advertising data',
      error: error.message
    });
  }
};

const getBrands = async (req, res) => {
  try {
    const includeHidden = String(req.query.includeHidden || '').toLowerCase() === 'true';
    const [brands] = await db.promise().query(
      includeHidden
        ? 'SELECT * FROM brand ORDER BY id DESC'
        : 'SELECT * FROM brand WHERE is_show = 1 ORDER BY id DESC'
    );
    
    res.json({
      success: true,
      data: brands.map((brand) => withImageUrl(brand, 'brands', ['image_url', 'BRAND_IMAGE', 'IMAGE', 'image', 'BRAND_IMG']))
    });
  } catch (error) {
    console.error('Error fetching brands:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching brand data',
      error: error.message
    });
  }
};

const getAppName = async (req, res) => {
  try {
    const [settings] = await db.promise().query('SELECT app_name FROM app_settings LIMIT 1');
    
    res.json({
      success: true,
      data: settings[0] || {}
    });
  } catch (error) {
    console.error('Error fetching app name:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching app name',
      error: error.message
    });
  }
};

const getAppSupport = async (req, res) => {
  try {
    const [settings] = await db.promise().query(
      'SELECT app_name, support_number, support_email FROM app_settings LIMIT 1'
    );
    
    res.json({
      success: true,
      data: settings[0] || {}
    });
  } catch (error) {
    console.error('Error fetching app support info:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching app support information',
      error: error.message
    });
  }
};

const getAppBankDetails = async (req, res) => {
  try {
    const [settings] = await db.promise().query(`
      SELECT 
        id, app_name, bank_name, branch, ifsc_code, 
        account_number, upi_image_url, created_at, updated_at 
      FROM app_settings 
      LIMIT 1
    `);
    
    const details = settings[0] || {};
    if (details.upi_image_url) {
      details.upi_image_url = publicMediaUrl(details.upi_image_url, 'settings') || details.upi_image_url;
    }

    res.json({
      success: true,
      data: details
    });
  } catch (error) {
    console.error('Error fetching app bank details:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching app bank details',
      error: error.message
    });
  }
};

const getStoreDetails = async (req, res) => {
  try {
    await ensureAppSettingsStoreColumns(db);
    const [settings] = await db.promise().query(`
      SELECT
        app_name,
        store_tagline,
        delivering_time,
        show_store_category,
        show_store_subcategory,
        show_store_brands,
        show_store_advertisement,
        show_store_details
      FROM app_settings
      LIMIT 1
    `);
    const row = settings[0] || {};

    res.json({
      success: true,
      data: {
        store_name: row.app_name || 'Shoppurs Shop',
        store_tagline: row.store_tagline || 'shop purchases made easy',
        delivering_time: row.delivering_time || '12 Hrs',
        show_store_category: Number(row.show_store_category ?? 1) === 1,
        show_store_subcategory: Number(row.show_store_subcategory ?? 1) === 1,
        show_store_brands: Number(row.show_store_brands ?? 1) === 1,
        show_store_advertisement: Number(row.show_store_advertisement ?? 1) === 1,
        show_store_details: Number(row.show_store_details ?? 1) === 1,
      }
    });
  } catch (error) {
    console.error('Error fetching store details:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching store details',
      error: error.message
    });
  }
};

module.exports = {
  getAdvertising,
  getBrands,
  getAppName,
  getAppSupport,
  getAppBankDetails,
  getStoreDetails
}; 