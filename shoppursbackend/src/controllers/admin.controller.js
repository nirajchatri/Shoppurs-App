const { pool: db } = require('../config/database');
const { ensureAppSettingsStoreColumns } = require('../utils/helpers');
const bcrypt = require('bcryptjs');
const path = require('path');
const QRCode = require('qrcode');
const { publicMediaUrl, restoreProductStock, omitPassword, auditActor, cartLineTotal, sumOrderItemTotals, attachOrderItemTotals, orderUnitValueSql } = require('../utils/helpers');
const { ensureInvoicePdf } = require('../utils/invoiceGenerator');
const { markLeadsConvertedByMobile } = require('../utils/leadCleanup');

// Create directory function
function createDirectory(dirPath) {
  const fs = require('fs');
  if (!fs.existsSync(dirPath)) {
    fs.mkdirSync(dirPath, { recursive: true });
  }
}

// Product Management APIs
const addProduct = async (req, res) => {
  const connection = await db.promise().getConnection();
  
  try {
    await connection.beginTransaction();

    const {
      prodSubCatId,
      prodName,
      prodCode,
      prodDesc,
      prodMrp,
      prodSp,
      prodReorderLevel,
      prodQoh,
      prodHsnCode,
      prodCgst,
      prodIgst,
      prodSgst,
      prodMfgDate,
      prodExpiryDate,
      prodMfgBy,
      prodCatId,
      prodBrandId,
      isBarcodeAvailable = 'N',
      productUnits = [], // Array of product units
      barcodes = [] // Array of barcodes
    } = req.body;

    // Parse JSON strings if they are strings
    const parseMaybeJson = (value, fallback) => {
      if (value == null || value === '') return fallback;
      if (typeof value === 'string') {
        try { return JSON.parse(value); } catch (_) { return fallback; }
      }
      return value;
    };
    const parsedProductUnits = parseMaybeJson(productUnits, []);
    const parsedBarcodes = parseMaybeJson(barcodes, []);

    // Get uploaded image filenames
    const prodImage1 = req.uploadedFiles?.prodImage1 || null;
    const prodImage2 = req.uploadedFiles?.prodImage2 || null;
    const prodImage3 = req.uploadedFiles?.prodImage3 || null;

    const nextBrandId = prodBrandId === undefined || prodBrandId === null || prodBrandId === ''
      ? null
      : parseInt(prodBrandId, 10) || null;

    // Insert product first
    const [result] = await connection.query(
      `INSERT INTO product_master (
        PROD_SUB_CAT_ID, PROD_NAME, PROD_CODE, PROD_DESC, PROD_MRP, PROD_SP,
        PROD_REORDER_LEVEL, PROD_QOH, PROD_HSN_CODE, PROD_CGST, PROD_IGST, PROD_SGST,
        PROD_MFG_DATE, PROD_EXPIRY_DATE, PROD_MFG_BY, PROD_IMAGE_1, PROD_IMAGE_2,
        PROD_IMAGE_3, PROD_CAT_ID, PROD_BRAND_ID, IS_BARCODE_AVAILABLE, DEL_STATUS,
        CREATED_BY, UPDATED_BY, CREATED_DATE, UPDATED_DATE
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'A', ?, ?, NOW(), NOW())`,
      [
        prodSubCatId, prodName, prodCode, prodDesc, prodMrp, prodSp,
        prodReorderLevel, prodQoh, prodHsnCode, prodCgst, prodIgst, prodSgst,
        prodMfgDate || null, prodExpiryDate || null, prodMfgBy, prodImage1, prodImage2,
        prodImage3, prodCatId, nextBrandId, isBarcodeAvailable,
        req.user.USERNAME, req.user.USERNAME
      ]
    );

    const productId = result.insertId;

    // Insert product units if provided
    if (parsedProductUnits && parsedProductUnits.length > 0) {
      const unitValues = parsedProductUnits.map(unit => [
        productId,
        unit.unitName,
        unit.unitValue,
        unit.unitRate,
        'A', // PU_STATUS - Active
        req.user.USERNAME,
        req.user.USERNAME,
        new Date(),
        new Date()
      ]);

      await connection.query(
        `INSERT INTO product_unit (
          PU_PROD_ID, PU_PROD_UNIT, PU_PROD_UNIT_VALUE, PU_PROD_RATE,
          PU_STATUS, CREATED_BY, UPDATED_BY, CREATED_DATE, UPDATED_DATE
        ) VALUES ?`,
        [unitValues]
      );
    }

    if (parsedBarcodes && parsedBarcodes.length > 0) {
      // Get the last barcode code
      const [lastBarcode] = await connection.query(
        'SELECT PRDB_CODE FROM product_barcodes ORDER BY PRDB_ID DESC LIMIT 1'
      );

      let nextNumber = 1;
      if (lastBarcode.length > 0) {
        const lastCode = lastBarcode[0].PRDB_CODE;
        const lastNumber = parseInt(lastCode.replace('BAR', ''));
        nextNumber = lastNumber + 1;
      }

      const barcodeValues = parsedBarcodes.map((barcode, index) => {
        const barcodeCode = `BAR${(nextNumber + index).toString().padStart(3, '0')}`;
        return [
          productId,
          barcodeCode,
          barcode.toString(), // Convert barcode to string in case it's a number
          'A' // SOLD_STATUS - Active
        ];
      });

      await connection.query(
        `INSERT INTO product_barcodes (
          PRDB_PROD_ID, PRDB_CODE, PRDB_BARCODE, SOLD_STATUS
        ) VALUES ?`,
        [barcodeValues]
      );

      // Update product to indicate it has barcodes
      await connection.query(
        'UPDATE product_master SET IS_BARCODE_AVAILABLE = "Y" WHERE PROD_ID = ?',
        [productId]
      );
    }

    await connection.commit();

    // Get the created product with all details
    const [createdProduct] = await connection.query(
      'SELECT * FROM product_master WHERE PROD_ID = ?',
      [productId]
    );

    // Get the product units
    const [productUnitsResult] = await connection.query(
      'SELECT * FROM product_unit WHERE PU_PROD_ID = ? AND PU_STATUS = "A"',
      [productId]
    );

    // Get the product barcodes
    const [productBarcodes] = await connection.query(
      'SELECT * FROM product_barcodes WHERE PRDB_PROD_ID = ? AND SOLD_STATUS = "A"',
      [productId]
    );

    res.status(201).json({
      success: true,
      message: 'Product added successfully',
      data: {
        product: {
          ...createdProduct[0],
          PROD_IMAGE_1: publicMediaUrl(createdProduct[0].PROD_IMAGE_1, 'products'),
          PROD_IMAGE_2: publicMediaUrl(createdProduct[0].PROD_IMAGE_2, 'products'),
          PROD_IMAGE_3: publicMediaUrl(createdProduct[0].PROD_IMAGE_3, 'products')
        },
        units: productUnitsResult,
        barcodes: productBarcodes
      }
    });
  } catch (error) {
    await connection.rollback();
    console.error('Add product error:', error);
    res.status(500).json({
      success: false,
      message: 'Error adding product',
      error: error.message
    });
  } finally {
    connection.release();
  }
};

const editProduct = async (req, res) => {
  const connection = await db.promise().getConnection();
  
  try {
    await connection.beginTransaction();
    
    const { productId } = req.params;
    const {
      prodSubCatId,
      prodName,
      prodCode,
      prodDesc,
      prodMrp,
      prodSp,
      prodReorderLevel,
      prodQoh,
      prodHsnCode,
      prodCgst,
      prodIgst,
      prodSgst,
      prodMfgDate,
      prodExpiryDate,
      prodMfgBy,
      prodCatId,
      prodBrandId,
      isBarcodeAvailable,
      productUnits = [], // Array of product units
      barcodes = [], // Array of barcodes
      removeImages = [] // Array of image numbers to remove (1, 2, or 3)
    } = req.body;

    const parseMaybeJson = (value, fallback) => {
      if (value == null || value === '') return fallback;
      if (typeof value === 'string') {
        try { return JSON.parse(value); } catch (_) { return fallback; }
      }
      return value;
    };

    // Parse JSON strings if they are strings
    const parsedProductUnits = parseMaybeJson(productUnits, []);
    const parsedBarcodes = parseMaybeJson(barcodes, []);
    const parsedRemoveImages = parseMaybeJson(removeImages, []).map((value) => parseInt(value, 10));
    const barcodesProvided = Object.prototype.hasOwnProperty.call(req.body, 'barcodes');

    // First check if product exists
    const [existingProduct] = await connection.query(
      'SELECT * FROM product_master WHERE PROD_ID = ?',
      [productId]
    );

    if (existingProduct.length === 0) {
      await connection.rollback();
      return res.status(404).json({
        success: false,
        message: 'Product not found'
      });
    }

    // Get uploaded image filenames
    const prodImage1 = req.uploadedFiles?.prodImage1 || null;
    const prodImage2 = req.uploadedFiles?.prodImage2 || null;
    const prodImage3 = req.uploadedFiles?.prodImage3 || null;

    // Prepare image update fields
    const currentProduct = existingProduct[0];
    const keep = (value, fallback) => (value == null || value === '' ? fallback : value);
    const nextBarcodeFlag = keep(isBarcodeAvailable, currentProduct.IS_BARCODE_AVAILABLE || 'N');
    const nextSubCatId = keep(prodSubCatId, currentProduct.PROD_SUB_CAT_ID);
    let nextCatId = keep(prodCatId, currentProduct.PROD_CAT_ID);
    if (nextSubCatId) {
      const [subRows] = await connection.query(
        'SELECT SUB_CATEGORY_CAT_ID FROM sub_category WHERE SUB_CATEGORY_ID = ?',
        [nextSubCatId]
      );
      if (subRows.length > 0) {
        nextCatId = subRows[0].SUB_CATEGORY_CAT_ID;
      }
    }
    const updatedImages = {
      PROD_IMAGE_1: parsedRemoveImages.includes(1) ? null : (prodImage1 || currentProduct.PROD_IMAGE_1),
      PROD_IMAGE_2: parsedRemoveImages.includes(2) ? null : (prodImage2 || currentProduct.PROD_IMAGE_2),
      PROD_IMAGE_3: parsedRemoveImages.includes(3) ? null : (prodImage3 || currentProduct.PROD_IMAGE_3)
    };

    let nextBrandId = currentProduct.PROD_BRAND_ID;
    if (Object.prototype.hasOwnProperty.call(req.body, 'prodBrandId')) {
      if (prodBrandId === null || prodBrandId === '' || prodBrandId === 'null') {
        nextBrandId = null;
      } else {
        nextBrandId = parseInt(prodBrandId, 10) || null;
      }
    }

    // Update product details
    await connection.query(
      `UPDATE product_master SET 
        PROD_SUB_CAT_ID = ?, PROD_NAME = ?, PROD_CODE = ?, PROD_DESC = ?,
        PROD_MRP = ?, PROD_SP = ?, PROD_REORDER_LEVEL = ?, PROD_QOH = ?,
        PROD_HSN_CODE = ?, PROD_CGST = ?, PROD_IGST = ?, PROD_SGST = ?,
        PROD_MFG_DATE = ?, PROD_EXPIRY_DATE = ?, PROD_MFG_BY = ?,
        PROD_IMAGE_1 = ?, PROD_IMAGE_2 = ?, PROD_IMAGE_3 = ?,
        PROD_CAT_ID = ?, PROD_BRAND_ID = ?, IS_BARCODE_AVAILABLE = ?, UPDATED_BY = ?, UPDATED_DATE = NOW()
      WHERE PROD_ID = ?`,
      [
        nextSubCatId,
        keep(prodName, currentProduct.PROD_NAME),
        keep(prodCode, currentProduct.PROD_CODE),
        keep(prodDesc, currentProduct.PROD_DESC),
        keep(prodMrp, currentProduct.PROD_MRP),
        keep(prodSp, currentProduct.PROD_SP),
        keep(prodReorderLevel, currentProduct.PROD_REORDER_LEVEL),
        keep(prodQoh, currentProduct.PROD_QOH),
        keep(prodHsnCode, currentProduct.PROD_HSN_CODE),
        keep(prodCgst, currentProduct.PROD_CGST),
        keep(prodIgst, currentProduct.PROD_IGST),
        keep(prodSgst, currentProduct.PROD_SGST),
        keep(prodMfgDate, currentProduct.PROD_MFG_DATE),
        keep(prodExpiryDate, currentProduct.PROD_EXPIRY_DATE),
        keep(prodMfgBy, currentProduct.PROD_MFG_BY),
        updatedImages.PROD_IMAGE_1, updatedImages.PROD_IMAGE_2, updatedImages.PROD_IMAGE_3,
        nextCatId, nextBrandId, nextBarcodeFlag, req.user.USERNAME, productId
      ]
    );

    // Handle product units
    if (parsedProductUnits && parsedProductUnits.length > 0) {
      // Deactivate all existing units
      await connection.query(
        'UPDATE product_unit SET PU_STATUS = "I" WHERE PU_PROD_ID = ?',
        [productId]
      );

      // Insert new units
      const unitValues = parsedProductUnits.map(unit => [
        productId,
        unit.unitName,
        unit.unitValue,
        unit.unitRate,
        'A', // PU_STATUS - Active
        req.user.USERNAME,
        req.user.USERNAME,
        new Date(),
        new Date()
      ]);

      await connection.query(
        `INSERT INTO product_unit (
          PU_PROD_ID, PU_PROD_UNIT, PU_PROD_UNIT_VALUE, PU_PROD_RATE,
          PU_STATUS, CREATED_BY, UPDATED_BY, CREATED_DATE, UPDATED_DATE
        ) VALUES ?`,
        [unitValues]
      );
    }

    // Replace barcodes only when the client sent a barcode list.
    // An empty list with barcode availability still enabled keeps existing barcodes.
    const shouldClearBarcodes = barcodesProvided && parsedBarcodes.length === 0 && String(nextBarcodeFlag).toUpperCase() === 'N';
    const shouldReplaceBarcodes = barcodesProvided && parsedBarcodes.length > 0;

    if (shouldClearBarcodes || shouldReplaceBarcodes) {
      await connection.query(
        'DELETE FROM product_barcodes WHERE PRDB_PROD_ID = ?',
        [productId]
      );
    }

    if (shouldReplaceBarcodes) {
      // Get the last barcode code
      const [lastBarcode] = await connection.query(
        'SELECT PRDB_CODE FROM product_barcodes ORDER BY PRDB_ID DESC LIMIT 1'
      );

      let nextNumber = 1;
      if (lastBarcode.length > 0) {
        const lastCode = lastBarcode[0].PRDB_CODE;
        const lastNumber = parseInt(String(lastCode).replace('BAR', ''), 10);
        nextNumber = Number.isFinite(lastNumber) ? lastNumber + 1 : 1;
      }

      const barcodeValues = parsedBarcodes.map((barcode, index) => {
        const barcodeCode = `BAR${(nextNumber + index).toString().padStart(3, '0')}`;
        return [
          productId,
          barcodeCode,
          barcode.toString(), // Convert barcode to string in case it's a number
          'A' // SOLD_STATUS - Active
        ];
      });

      await connection.query(
        `INSERT INTO product_barcodes (
          PRDB_PROD_ID, PRDB_CODE, PRDB_BARCODE, SOLD_STATUS
        ) VALUES ?`,
        [barcodeValues]
      );

      // Update product to indicate it has barcodes
      await connection.query(
        'UPDATE product_master SET IS_BARCODE_AVAILABLE = "Y" WHERE PROD_ID = ?',
        [productId]
      );
    } else if (shouldClearBarcodes) {
      await connection.query(
        'UPDATE product_master SET IS_BARCODE_AVAILABLE = "N" WHERE PROD_ID = ?',
        [productId]
      );
    }

    await connection.commit();

    // Get updated product details
    const [updatedProduct] = await connection.query(
      'SELECT * FROM product_master WHERE PROD_ID = ?',
      [productId]
    );

    // Get active units
    const [activeUnits] = await connection.query(
      'SELECT * FROM product_unit WHERE PU_PROD_ID = ? AND PU_STATUS = "A"',
      [productId]
    );

    // Get active barcodes
    const [activeBarcodes] = await connection.query(
      'SELECT * FROM product_barcodes WHERE PRDB_PROD_ID = ? AND SOLD_STATUS = "A"',
      [productId]
    );

    res.json({
      success: true,
      message: 'Product updated successfully',
      data: {
        product: {
          ...updatedProduct[0],
          PROD_IMAGE_1: publicMediaUrl(updatedProduct[0].PROD_IMAGE_1, 'products'),
          PROD_IMAGE_2: publicMediaUrl(updatedProduct[0].PROD_IMAGE_2, 'products'),
          PROD_IMAGE_3: publicMediaUrl(updatedProduct[0].PROD_IMAGE_3, 'products')
        },
        units: activeUnits,
        barcodes: activeBarcodes
      }
    });
  } catch (error) {
    await connection.rollback();
    console.error('Edit product error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating product',
      error: error.message
    });
  } finally {
    connection.release();
  }
};

// Category Management APIs
const toShowFlag = (value, fallback = 1) => {
  if (value === undefined || value === null || value === '') return fallback;
  if (typeof value === 'boolean') return value ? 1 : 0;
  const normalized = String(value).trim().toLowerCase();
  if (['1', 'true', 'yes', 'show', 'on', 'y'].includes(normalized)) return 1;
  if (['0', 'false', 'no', 'hide', 'off', 'n'].includes(normalized)) return 0;
  return fallback;
};

const addCategory = async (req, res) => {
  try {
    const categoryName = String(req.body.categoryName || '').trim();
    const catImage = req.uploadedFile?.filename || String(req.body.catImage || '').trim() || null;
    const isShow = toShowFlag(req.body.isShow ?? req.body.is_show, 1);

    if (!categoryName) {
      return res.status(400).json({
        success: false,
        message: 'Category name is required'
      });
    }

    if (!catImage) {
      return res.status(400).json({
        success: false,
        message: 'Category image is required'
      });
    }

    const [result] = await db.promise().query(
      `INSERT INTO category (
        CATEGORY_NAME, CAT_IMAGE, DEL_STATUS, is_show, CREATED_BY, UPDATED_BY, CREATED_DATE, UPDATED_DATE
      ) VALUES (?, ?, '0', ?, ?, ?, NOW(), NOW())`,
      [categoryName, catImage, isShow, req.user.USERNAME, req.user.USERNAME]
    );

    res.status(201).json({
      success: true,
      message: 'Category added successfully',
      categoryId: result.insertId,
      data: {
        CATEGORY_ID: result.insertId,
        CATEGORY_NAME: categoryName,
        CAT_IMAGE: catImage,
        is_show: isShow
      }
    });
  } catch (error) {
    console.error('Add category error:', error);
    res.status(500).json({
      success: false,
      message: 'Error adding category',
      error: error.message
    });
  }
};

const editCategory = async (req, res) => {
  try {
    const { categoryId } = req.params;
    const categoryName = String(req.body.categoryName || '').trim();
    const isShow = toShowFlag(req.body.isShow ?? req.body.is_show, 1);

    if (!categoryName) {
      return res.status(400).json({
        success: false,
        message: 'Category name is required'
      });
    }

    const [existing] = await db.promise().query(
      'SELECT CATEGORY_ID, CAT_IMAGE FROM category WHERE CATEGORY_ID = ? AND DEL_STATUS != ?',
      [categoryId, 'Y']
    );

    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Category not found'
      });
    }

    const catImage = req.uploadedFile?.filename || String(req.body.catImage || '').trim() || existing[0].CAT_IMAGE;

    await db.promise().query(
      `UPDATE category SET 
        CATEGORY_NAME = ?, CAT_IMAGE = ?, is_show = ?, UPDATED_BY = ?, UPDATED_DATE = NOW()
      WHERE CATEGORY_ID = ?`,
      [categoryName, catImage, isShow, req.user.USERNAME, categoryId]
    );

    res.json({
      success: true,
      message: 'Category updated successfully',
      data: {
        CATEGORY_ID: Number(categoryId),
        CATEGORY_NAME: categoryName,
        CAT_IMAGE: catImage,
        is_show: isShow
      }
    });
  } catch (error) {
    console.error('Edit category error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating category',
      error: error.message
    });
  }
};

const addSubCategory = async (req, res) => {
  try {
    const subCategoryName = String(req.body.subCategoryName || '').trim();
    const categoryId = Number(req.body.categoryId);
    const subCatImage = req.uploadedFile?.filename || String(req.body.subCatImage || '').trim() || null;
    const isShow = toShowFlag(req.body.isShow ?? req.body.is_show, 1);

    if (!subCategoryName) {
      return res.status(400).json({
        success: false,
        message: 'Sub category name is required'
      });
    }

    if (!categoryId) {
      return res.status(400).json({
        success: false,
        message: 'Parent category is required'
      });
    }

    if (!subCatImage) {
      return res.status(400).json({
        success: false,
        message: 'Sub category image is required'
      });
    }

    const [categories] = await db.promise().query(
      'SELECT CATEGORY_ID FROM category WHERE CATEGORY_ID = ? AND DEL_STATUS != ?',
      [categoryId, 'Y']
    );

    if (categories.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Parent category not found'
      });
    }

    const [result] = await db.promise().query(
      `INSERT INTO sub_category (
        SUB_CATEGORY_NAME, SUB_CATEGORY_CAT_ID, SUB_CAT_IMAGE, DEL_STATUS, is_show,
        CREATED_BY, UPDATED_BY, CREATED_DATE, UPDATED_DATE
      ) VALUES (?, ?, ?, '0', ?, ?, ?, NOW(), NOW())`,
      [subCategoryName, categoryId, subCatImage, isShow, req.user.USERNAME, req.user.USERNAME]
    );

    res.status(201).json({
      success: true,
      message: 'Sub category added successfully',
      subCategoryId: result.insertId,
      data: {
        SUB_CATEGORY_ID: result.insertId,
        SUB_CATEGORY_NAME: subCategoryName,
        SUB_CATEGORY_CAT_ID: categoryId,
        SUB_CAT_IMAGE: subCatImage,
        is_show: isShow
      }
    });
  } catch (error) {
    console.error('Add subcategory error:', error);
    res.status(500).json({
      success: false,
      message: 'Error adding sub category',
      error: error.message
    });
  }
};

const editSubCategory = async (req, res) => {
  try {
    const { subCategoryId } = req.params;
    const subCategoryName = String(req.body.subCategoryName || '').trim();
    const categoryId = Number(req.body.categoryId);
    const isShow = toShowFlag(req.body.isShow ?? req.body.is_show, 1);

    if (!subCategoryName) {
      return res.status(400).json({
        success: false,
        message: 'Sub category name is required'
      });
    }

    if (!categoryId) {
      return res.status(400).json({
        success: false,
        message: 'Parent category is required'
      });
    }

    const [existing] = await db.promise().query(
      'SELECT SUB_CATEGORY_ID, SUB_CAT_IMAGE FROM sub_category WHERE SUB_CATEGORY_ID = ? AND DEL_STATUS != ?',
      [subCategoryId, 'Y']
    );

    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Sub category not found'
      });
    }

    const [categories] = await db.promise().query(
      'SELECT CATEGORY_ID FROM category WHERE CATEGORY_ID = ? AND DEL_STATUS != ?',
      [categoryId, 'Y']
    );

    if (categories.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Parent category not found'
      });
    }

    const subCatImage = req.uploadedFile?.filename || String(req.body.subCatImage || '').trim() || existing[0].SUB_CAT_IMAGE;

    await db.promise().query(
      `UPDATE sub_category SET
        SUB_CATEGORY_NAME = ?, SUB_CATEGORY_CAT_ID = ?, SUB_CAT_IMAGE = ?, is_show = ?,
        UPDATED_BY = ?, UPDATED_DATE = NOW()
      WHERE SUB_CATEGORY_ID = ?`,
      [subCategoryName, categoryId, subCatImage, isShow, req.user.USERNAME, subCategoryId]
    );

    res.json({
      success: true,
      message: 'Sub category updated successfully',
      data: {
        SUB_CATEGORY_ID: Number(subCategoryId),
        SUB_CATEGORY_NAME: subCategoryName,
        SUB_CATEGORY_CAT_ID: categoryId,
        SUB_CAT_IMAGE: subCatImage,
        is_show: isShow
      }
    });
  } catch (error) {
    console.error('Edit subcategory error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating sub category',
      error: error.message
    });
  }
};

const addBrand = async (req, res) => {
  try {
    const brandName = String(req.body.brandName || '').trim();
    const brandImage = req.uploadedFile?.filename || String(req.body.brandImage || req.body.image_url || '').trim() || null;
    const isShow = toShowFlag(req.body.isShow ?? req.body.is_show, 1);

    if (!brandName) {
      return res.status(400).json({
        success: false,
        message: 'Brand name is required'
      });
    }

    if (!brandImage) {
      return res.status(400).json({
        success: false,
        message: 'Brand image is required'
      });
    }

    const [result] = await db.promise().query(
      `INSERT INTO brand (brand_name, image_url, is_show, created_at)
       VALUES (?, ?, ?, NOW())`,
      [brandName, brandImage, isShow]
    );

    res.status(201).json({
      success: true,
      message: 'Brand added successfully',
      brandId: result.insertId,
      data: {
        id: result.insertId,
        brand_name: brandName,
        image_url: brandImage,
        is_show: isShow
      }
    });
  } catch (error) {
    console.error('Add brand error:', error);
    res.status(500).json({
      success: false,
      message: 'Error adding brand',
      error: error.message
    });
  }
};

const editBrand = async (req, res) => {
  try {
    const { brandId } = req.params;
    const brandName = String(req.body.brandName || '').trim();
    const isShow = toShowFlag(req.body.isShow ?? req.body.is_show, 1);

    if (!brandName) {
      return res.status(400).json({
        success: false,
        message: 'Brand name is required'
      });
    }

    const [existing] = await db.promise().query(
      'SELECT id, image_url FROM brand WHERE id = ?',
      [brandId]
    );

    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Brand not found'
      });
    }

    const brandImage = req.uploadedFile?.filename || String(req.body.brandImage || req.body.image_url || '').trim() || existing[0].image_url;

    await db.promise().query(
      'UPDATE brand SET brand_name = ?, image_url = ?, is_show = ? WHERE id = ?',
      [brandName, brandImage, isShow, brandId]
    );

    res.json({
      success: true,
      message: 'Brand updated successfully',
      data: {
        id: Number(brandId),
        brand_name: brandName,
        image_url: brandImage,
        is_show: isShow
      }
    });
  } catch (error) {
    console.error('Edit brand error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating brand',
      error: error.message
    });
  }
};

// User Management APIs
const fetchUsers = async (req, res) => {
  try {
    const { page = 1, limit = 10, userType } = req.query;
    const offset = (page - 1) * limit;

    let whereClause = 'WHERE ISACTIVE = "Y"';
    let params = [];

    if (userType) {
      whereClause += ' AND USER_TYPE = ?';
      params.push(userType);
    }

    const [users] = await db.promise().query(
      `SELECT USER_ID, UL_ID, USERNAME, EMAIL, MOBILE, CITY, PROVINCE, ZIP, 
       ADDRESS, PHOTO, USER_TYPE, CREATED_DATE, UPDATED_DATE
       FROM user_info ${whereClause}
       ORDER BY CREATED_DATE DESC
       LIMIT ? OFFSET ?`,
      [...params, parseInt(limit), offset]
    );

    const [countResult] = await db.promise().query(
      `SELECT COUNT(*) as total FROM user_info ${whereClause}`,
      params
    );

    res.json({
      success: true,
      data: {
        users,
        pagination: {
          currentPage: parseInt(page),
          totalPages: Math.ceil(countResult[0].total / limit),
          totalUsers: countResult[0].total,
          limit: parseInt(limit)
        }
      }
    });
  } catch (error) {
    console.error('Fetch users error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching users',
      error: error.message
    });
  }
};

const searchUsers = async (req, res) => {
  try {
    const { query, page = 1, limit = 10 } = req.query;
    const offset = (page - 1) * limit;

    if (!query) {
      return res.status(400).json({
        success: false,
        message: 'Search query is required'
      });
    }

    const searchPattern = `%${query}%`;
    const [users] = await db.promise().query(
      `SELECT USER_ID, UL_ID, USERNAME, EMAIL, MOBILE, CITY, PROVINCE, ZIP, 
       ADDRESS, PHOTO, USER_TYPE, CREATED_DATE, UPDATED_DATE
       FROM user_info 
       WHERE ISACTIVE = "Y" AND (
         USERNAME LIKE ? OR EMAIL LIKE ? OR MOBILE LIKE ?
       )
       ORDER BY CREATED_DATE DESC
       LIMIT ? OFFSET ?`,
      [searchPattern, searchPattern, searchPattern, parseInt(limit), offset]
    );

    res.json({
      success: true,
      data: users,
      searchQuery: query
    });
  } catch (error) {
    console.error('Search users error:', error);
    res.status(500).json({
      success: false,
      message: 'Error searching users',
      error: error.message
    });
  }
};

const editUser = async (req, res) => {
  const fs = require('fs');
  try {
    const { userId } = req.params;
    const {
      username,
      email,
      mobile,
      city,
      province,
      zip,
      address,
      userType,
      isActive
    } = req.body;

    const [existingRows] = await db.promise().query(
      `SELECT USER_ID, UL_ID, USERNAME, EMAIL, MOBILE, CITY, PROVINCE, ZIP, ADDRESS,
              PHOTO, USER_TYPE, ISACTIVE
       FROM user_info
       WHERE USER_ID = ? AND USER_TYPE IN ('admin', 'employee')`,
      [userId]
    );

    if (existingRows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'User not found or not an admin/employee'
      });
    }

    const existing = existingRows[0];
    const nextUsername = username !== undefined ? String(username).trim() : existing.USERNAME;
    const nextEmail = email !== undefined ? String(email).trim() : existing.EMAIL;
    const nextMobile = mobile !== undefined ? String(mobile).trim() : existing.MOBILE;
    const nextCity = city !== undefined ? String(city).trim() : existing.CITY;
    const nextProvince = province !== undefined ? String(province).trim() : existing.PROVINCE;
    const nextZip = zip !== undefined ? String(zip).trim() : existing.ZIP;
    const nextAddress = address !== undefined ? String(address).trim() : existing.ADDRESS;
    const nextUserType = userType !== undefined && ['admin', 'employee'].includes(userType)
      ? userType
      : existing.USER_TYPE;
    const nextIsActive = isActive !== undefined && ['Y', 'N'].includes(isActive)
      ? isActive
      : existing.ISACTIVE;

    if (!nextUsername || nextUsername.length < 2) {
      return res.status(400).json({
        success: false,
        message: 'Username must be at least 2 characters long'
      });
    }
    if (!nextEmail) {
      return res.status(400).json({
        success: false,
        message: 'Email is required'
      });
    }
    if (!nextMobile) {
      return res.status(400).json({
        success: false,
        message: 'Mobile number is required'
      });
    }

    let nextPhoto = existing.PHOTO;
    if (req.uploadedFile) {
      if (existing.PHOTO) {
        const oldPhotoPath = path.join(__dirname, '../../', existing.PHOTO);
        if (fs.existsSync(oldPhotoPath)) {
          try {
            fs.unlinkSync(oldPhotoPath);
          } catch (deleteError) {
            console.log('Could not delete old profile photo:', deleteError.message);
          }
        }
      }
      nextPhoto = `uploads/users/profiles/${req.uploadedFile.filename}`;
    }

    await db.promise().query(
      `UPDATE user_info SET 
        USERNAME = ?, EMAIL = ?, MOBILE = ?, CITY = ?, PROVINCE = ?, ZIP = ?,
        ADDRESS = ?, PHOTO = ?, USER_TYPE = ?, ISACTIVE = ?, UPDATED_BY = ?, UPDATED_DATE = NOW()
      WHERE USER_ID = ?`,
      [
        nextUsername, nextEmail, nextMobile, nextCity, nextProvince, nextZip, nextAddress,
        nextPhoto, nextUserType, nextIsActive, auditActor(req.user), userId
      ]
    );

    const [updatedRows] = await db.promise().query(
      `SELECT USER_ID, UL_ID, USERNAME, EMAIL, MOBILE, CITY, PROVINCE, ZIP, ADDRESS,
              PHOTO, FCM_TOKEN, CREATED_DATE, CREATED_BY, UPDATED_DATE, UPDATED_BY,
              USER_TYPE, ISACTIVE, is_otp_verify
       FROM user_info WHERE USER_ID = ?`,
      [userId]
    );

    const updatedUser = updatedRows[0];
    updatedUser.photo_url = publicMediaUrl(updatedUser.PHOTO, 'users/profiles') || null;

    res.json({
      success: true,
      message: 'User updated successfully',
      data: {
        user: updatedUser
      }
    });
  } catch (error) {
    console.error('Edit user error:', error);

    if (req.uploadedFile) {
      const uploadedFilePath = path.join(
        __dirname,
        '../../uploads/users/profiles/',
        req.uploadedFile.filename
      );
      if (fs.existsSync(uploadedFilePath)) {
        try {
          fs.unlinkSync(uploadedFilePath);
        } catch (deleteError) {
          console.log('Could not clean up uploaded file:', deleteError.message);
        }
      }
    }

    res.status(500).json({
      success: false,
      message: 'Error updating user',
      error: error.message
    });
  }
};

// Order Management APIs
const fetchAllOrders = async (req, res) => {
  try {
    const { page = 1, limit = 20, status, startDate, endDate } = req.query;
    const offset = (page - 1) * limit;

    let whereClause = '';
    let params = [];

    const conditions = [];
    if (status) {
      conditions.push('co.CO_STATUS = ?');
      params.push(status);
    }
    if (startDate) {
      conditions.push('co.CREATED_DATE >= ?');
      params.push(startDate);
    }
    if (endDate) {
      conditions.push('co.CREATED_DATE <= ?');
      params.push(endDate);
    }

    if (conditions.length > 0) {
      whereClause = 'WHERE ' + conditions.join(' AND ');
    }

    // Fetch orders with user details, retailer photo, and item count
    const [orders] = await db.promise().query(
      `SELECT 
        co.CO_ID as ORDER_ID, 
        co.CO_NO as ORDER_NUMBER, 
        co.CO_CUST_CODE as USER_ID,
        co.CO_TOTAL_AMT as ORDER_TOTAL, 
        co.CO_STATUS as ORDER_STATUS, 
        co.CO_DELIVERY_ADDRESS as DELIVERY_ADDRESS,
        co.CO_DELIVERY_CITY as DELIVERY_CITY,
        co.CO_DELIVERY_STATE as DELIVERY_STATE,
        co.CO_DELIVERY_COUNTRY as DELIVERY_COUNTRY,
        co.CO_PINCODE as DELIVERY_PINCODE,
        '' as DELIVERY_LANDMARK,
        co.CO_PAYMENT_MODE as PAYMENT_METHOD, 
        co.CO_IMAGE as PAYMENT_IMAGE,
        co.CO_DELIVERY_NOTE as ORDER_NOTES,
        co.CREATED_DATE,
        co.UPDATED_DATE,
        co.CO_CUST_NAME as CUSTOMER_NAME,
        u.EMAIL as CUSTOMER_EMAIL,
        co.CO_CUST_MOBILE as CUSTOMER_MOBILE,
        r.RET_ID,
        r.RET_SHOP_NAME,
        r.RET_PHOTO,
        COUNT(cod.COD_ID) as TOTAL_ITEMS
       FROM cust_order co 
       LEFT JOIN user_info u ON co.CO_CUST_MOBILE = u.MOBILE
       LEFT JOIN retailer_info r ON r.RET_MOBILE_NO = co.CO_CUST_MOBILE AND r.RET_DEL_STATUS = 'active'
       LEFT JOIN cust_order_details cod ON co.CO_ID = cod.COD_CO_ID
       ${whereClause}
       GROUP BY co.CO_ID
       ORDER BY co.CREATED_DATE DESC
       LIMIT ? OFFSET ?`,
      [...params, parseInt(limit), offset]
    );

    // Get total count for pagination
    const [countResult] = await db.promise().query(
      `SELECT COUNT(DISTINCT co.CO_ID) as total 
       FROM cust_order co 
       LEFT JOIN user_info u ON co.CO_CUST_MOBILE = u.MOBILE
       ${whereClause}`,
      params
    );

    const ordersWithTotals = await attachOrderItemTotals(orders);
    const mappedOrders = ordersWithTotals.map((order) => ({
      ...order,
      RET_PHOTO: publicMediaUrl(order.RET_PHOTO, 'retailers/profiles') || order.RET_PHOTO,
    }));

    res.json({
      success: true,
      data: {
        orders: mappedOrders,
        pagination: {
          currentPage: parseInt(page),
          totalPages: Math.ceil(countResult[0].total / limit),
          totalOrders: countResult[0].total,
          limit: parseInt(limit)
        }
      }
    });
  } catch (error) {
    console.error('Fetch orders error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching orders',
      error: error.message
    });
  }
};

const editOrderStatus = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { status, orderNotes, invoiceUrl } = req.body;

    // Check if order exists
    const [existingOrder] = await db.promise().query(
      'SELECT CO_ID, CO_NO, CO_STATUS, CREATED_DATE FROM cust_order WHERE CO_ID = ?',
      [orderId]
    );

    if (existingOrder.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Order not found'
      });
    }

    // Validate status
    const validStatuses = ['pending', 'confirmed', 'processing', 'shipped', 'delivered', 'cancelled'];
    if (status && !validStatuses.includes(status)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid order status. Valid statuses are: ' + validStatuses.join(', ')
      });
    }

    // Build update query based on status
    let updateQuery, updateParams;
    
    if (status === 'delivered' && invoiceUrl) {
      // If marking as delivered and invoice URL provided, update status, notes, and invoice URL
      updateQuery = `UPDATE cust_order SET 
        CO_STATUS = ?, 
        CO_DELIVERY_NOTE = ?, 
        INVOICE_URL = ?,
        UPDATED_DATE = NOW()
      WHERE CO_ID = ?`;
      updateParams = [status, orderNotes, invoiceUrl, orderId];
      
      // Also update payment status to completed if it was pending
      await db.promise().query(
        'UPDATE cust_payment SET PAYMENT_STATUS = ? WHERE PAYMENT_PAYMENT_INVOICE_NO = ? AND PAYMENT_STATUS IN ("pending", "cod")',
        ['done', existingOrder[0].CO_NO]
      );
    } else {
      // Standard status update
      updateQuery = `UPDATE cust_order SET 
        CO_STATUS = ?, 
        CO_DELIVERY_NOTE = ?, 
        UPDATED_DATE = NOW()
      WHERE CO_ID = ?`;
      updateParams = [status, orderNotes, orderId];
    }

    const previousStatus = String(existingOrder[0].CO_STATUS || '').toLowerCase();
    if (status === 'cancelled' && previousStatus !== 'cancelled' && previousStatus !== 'delivered') {
      await restoreProductStock(db.promise(), orderId, existingOrder[0].CREATED_DATE);
    }

    // Update order
    const [result] = await db.promise().query(updateQuery, updateParams);

    if (String(status || '').toLowerCase() === 'delivered') {
      await ensureInvoicePdf(orderId, { required: true });
    }

    res.json({
      success: true,
      message: 'Order status updated successfully'
    });
  } catch (error) {
    console.error('Edit order status error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating order status',
      error: error.message
    });
  }
};

// Add new function to get order details with items
const getOrderDetails = async (req, res) => {
  try {
    const { orderId } = req.params;

    // Get order details with customer info and order creator
    const [orderResult] = await db.promise().query(
      `SELECT 
        co.CO_ID as ORDER_ID, 
        co.CO_NO as ORDER_NUMBER, 
        co.CO_CUST_CODE as USER_ID,
        co.CO_TOTAL_AMT as ORDER_TOTAL, 
        co.CO_STATUS as ORDER_STATUS, 
        co.CO_DELIVERY_ADDRESS as DELIVERY_ADDRESS,
        co.CO_DELIVERY_CITY as DELIVERY_CITY,
        co.CO_DELIVERY_STATE as DELIVERY_STATE,
        co.CO_DELIVERY_COUNTRY as DELIVERY_COUNTRY,
        co.CO_PINCODE as DELIVERY_PINCODE,
        '' as DELIVERY_LANDMARK,
        co.CO_PAYMENT_MODE as PAYMENT_METHOD, 
        co.CO_DELIVERY_NOTE as ORDER_NOTES,
        co.CO_IMAGE as PAYMENT_IMAGE_LEGACY,
        COALESCE(NULLIF(co.PAYMENT_IMAGE, ''), co.CO_IMAGE) as PAYMENT_IMAGE,
        co.INVOICE_URL,
        co.CREATED_DATE,
        co.UPDATED_DATE,
        co.CREATED_BY,
        co.CO_CUST_NAME as CUSTOMER_NAME,
        u.EMAIL as CUSTOMER_EMAIL,
        co.CO_CUST_MOBILE as CUSTOMER_MOBILE,
        u.ADDRESS as CUSTOMER_ADDRESS,
        emp.USER_ID as EMPLOYEE_ID,
        emp.USERNAME as EMPLOYEE_NAME,
        emp.PHOTO as EMPLOYEE_PHOTO,
        emp.USER_TYPE as EMPLOYEE_TYPE,
        emp.MOBILE as EMPLOYEE_MOBILE
       FROM cust_order co 
       LEFT JOIN user_info u ON co.CO_CUST_MOBILE = u.MOBILE
       LEFT JOIN user_info emp ON emp.USER_ID = CAST(co.CREATED_BY AS UNSIGNED)
       WHERE co.CO_ID = ?`,
      [orderId]
    );

    if (orderResult.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Order not found'
      });
    }

    // Get order items
    const [orderItems] = await db.promise().query(
      `SELECT 
        cod.COD_ID as ORDER_ITEM_ID,
        cod.PROD_ID,
        '' as UNIT_ID,
        cod.COD_QTY as QUANTITY,
        cod.PROD_SP as UNIT_PRICE,
        cod.PROD_NAME,
        cod.PROD_CODE,
        cod.PROD_DESC,
        cod.PROD_IMAGE_1,
        cod.PROD_UNIT as PU_PROD_UNIT,
        ${orderUnitValueSql('cod')} as PU_PROD_UNIT_VALUE
       FROM cust_order_details cod
       WHERE cod.COD_CO_ID = ?`,
      [orderId]
    );
    orderItems.forEach((item) => {
      item.TOTAL_PRICE = cartLineTotal(item.UNIT_PRICE, item.QUANTITY, item.PU_PROD_UNIT_VALUE);
      item.PROD_IMAGE_1 = publicMediaUrl(item.PROD_IMAGE_1, 'products') || item.PROD_IMAGE_1;
    });

    // Get retailer info based on customer's phone number
    const [retailerInfo] = await db.promise().query(
      `SELECT 
        RET_ID,
        RET_CODE,
        RET_TYPE,
        RET_NAME,
        RET_SHOP_NAME,
        RET_MOBILE_NO,
        RET_ADDRESS,
        RET_PIN_CODE,
        RET_EMAIL_ID,
        RET_PHOTO,
        RET_COUNTRY,
        RET_STATE,
        RET_CITY,
        RET_GST_NO,
        RET_LAT,
        RET_LONG,
        RET_DEL_STATUS,
        SHOP_OPEN_STATUS,
        BARCODE_URL
       FROM retailer_info
       WHERE RET_MOBILE_NO = ? AND RET_DEL_STATUS != 'Y'
       LIMIT 1`,
      [orderResult[0].CUSTOMER_MOBILE]
    );

    let invoiceUrl = orderResult[0].INVOICE_URL;
    try {
      invoiceUrl = await ensureInvoicePdf(orderId) || invoiceUrl;
    } catch (invoiceError) {
      console.error('Ensure invoice error:', invoiceError);
    }

    const orderRow = orderResult[0];
    const employeeType = String(orderRow.EMPLOYEE_TYPE || '').toLowerCase();
    const employeeInfo =
      orderRow.EMPLOYEE_ID && (employeeType === 'employee' || employeeType === 'admin')
        ? {
            USER_ID: orderRow.EMPLOYEE_ID,
            USERNAME: orderRow.EMPLOYEE_NAME,
            PHOTO: publicMediaUrl(orderRow.EMPLOYEE_PHOTO, 'users/profiles') || orderRow.EMPLOYEE_PHOTO,
            USER_TYPE: orderRow.EMPLOYEE_TYPE,
            MOBILE: orderRow.EMPLOYEE_MOBILE,
          }
        : null;

    const retailer = retailerInfo[0]
      ? {
          ...retailerInfo[0],
          RET_PHOTO:
            publicMediaUrl(retailerInfo[0].RET_PHOTO, 'retailers/profiles') ||
            retailerInfo[0].RET_PHOTO,
        }
      : null;

    const {
      EMPLOYEE_ID,
      EMPLOYEE_NAME,
      EMPLOYEE_PHOTO,
      EMPLOYEE_TYPE,
      EMPLOYEE_MOBILE,
      ...orderFields
    } = orderRow;

    const orderDetails = {
      ...orderFields,
      ORDER_TOTAL: sumOrderItemTotals(orderItems),
      ORDER_ITEMS: orderItems,
      RETAILER_INFO: retailer,
      EMPLOYEE_INFO: employeeInfo,
      PAYMENT_IMAGE: orderRow.PAYMENT_IMAGE,
      INVOICE_URL: publicMediaUrl(invoiceUrl, 'invoice') || invoiceUrl
    };

    res.json({
      success: true,
      data: orderDetails
    });
  } catch (error) {
    console.error('Get order details error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching order details',
      error: error.message
    });
  }
};

// Retailer Management APIs
const getAllRetailers = async (req, res) => {
  try {
    const { page = 1, limit = 10, status } = req.query;
    const offset = (page - 1) * limit;

    let whereClause = '';
    let params = [];

    if (status) {
      whereClause = 'WHERE RET_DEL_STATUS = ?';
      params.push(status);
    }

    const [retailers] = await db.promise().query(
      `SELECT RET_ID, RET_CODE, RET_TYPE, RET_NAME, RET_SHOP_NAME, RET_MOBILE_NO,
       RET_ADDRESS, RET_PIN_CODE,RET_PHOTO, RET_EMAIL_ID, RET_COUNTRY, RET_STATE, RET_CITY,
       RET_GST_NO, RET_DEL_STATUS, SHOP_OPEN_STATUS, CREATED_DATE
       FROM retailer_info ${whereClause}
       ORDER BY CREATED_DATE DESC
       LIMIT ? OFFSET ?`,
      [...params, parseInt(limit), offset]
    );

    const [countResult] = await db.promise().query(
      `SELECT COUNT(*) as total FROM retailer_info ${whereClause}`,
      params
    );

    res.json({
      success: true,
      data: {
        retailers,
        pagination: {
          currentPage: parseInt(page),
          totalPages: Math.ceil(countResult[0].total / limit),
          totalRetailers: countResult[0].total,
          limit: parseInt(limit)
        }
      }
    });
  } catch (error) {
    console.error('Get retailers error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching retailers',
      error: error.message
    });
  }
};

const addRetailer = async (req, res) => {
  try {
    const {
      retCode,
      retType,
      retName,
      retShopName,
      retMobileNo,
      retAddress,
      retPinCode,
      retEmailId,
      retPhoto,
      retCountry,
      retState,
      retCity,
      retGstNo,
      retLat,
      retLong
    } = req.body;

    const [result] = await db.promise().query(
      `INSERT INTO retailer_info (
        RET_CODE, RET_TYPE, RET_NAME, RET_SHOP_NAME, RET_MOBILE_NO, RET_ADDRESS,
        RET_PIN_CODE, RET_EMAIL_ID, RET_PHOTO, RET_COUNTRY, RET_STATE, RET_CITY,
        RET_GST_NO, RET_LAT, RET_LONG, RET_DEL_STATUS, CREATED_DATE, UPDATED_DATE,
        CREATED_BY, UPDATED_BY
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', NOW(), NOW(), ?, ?)`,
      [
        retCode, retType, retName, retShopName, retMobileNo, retAddress,
        retPinCode, retEmailId, retPhoto, retCountry, retState, retCity,
        retGstNo, retLat, retLong, req.user.USERNAME, req.user.USERNAME
      ]
    );

    res.status(201).json({
      success: true,
      message: 'Retailer added successfully',
      retailerId: result.insertId
    });
  } catch (error) {
    console.error('Add retailer error:', error);
    res.status(500).json({
      success: false,
      message: 'Error adding retailer',
      error: error.message
    });
  }
};

const editRetailer = async (req, res) => {
  try {
    const { retailerId } = req.params;
    const {
      RET_CODE,
      RET_TYPE,
      RET_NAME,
      RET_SHOP_NAME,
      RET_MOBILE_NO,
      RET_ADDRESS,
      RET_PIN_CODE,
      RET_EMAIL_ID,
      RET_COUNTRY,
      RET_STATE,
      RET_CITY,
      RET_GST_NO,
      RET_LAT,
      RET_LONG,
      RET_DEL_STATUS,
      SHOP_OPEN_STATUS,
      BARCODE_URL
    } = req.body;

    // Validate retailer exists
    const [existingRetailer] = await db.promise().query(`
      SELECT RET_ID FROM retailer_info 
      WHERE RET_ID = ?
    `, [retailerId]);

    if (existingRetailer.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Retailer not found'
      });
    }

    // Build dynamic update query based on provided fields
    const updateFields = [];
    const updateValues = [];

    if (RET_CODE !== undefined) {
      updateFields.push('RET_CODE = ?');
      updateValues.push(RET_CODE);
    }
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
    if (RET_MOBILE_NO !== undefined) {
      // Validate mobile number format
      const mobileRegex = /^[6-9]\d{9}$/;
      if (!mobileRegex.test(RET_MOBILE_NO)) {
        return res.status(400).json({
          success: false,
          message: 'Invalid mobile number format'
        });
      }
      updateFields.push('RET_MOBILE_NO = ?');
      updateValues.push(RET_MOBILE_NO);
    }
    if (RET_ADDRESS !== undefined) {
      updateFields.push('RET_ADDRESS = ?');
      updateValues.push(RET_ADDRESS);
    }
    if (RET_PIN_CODE !== undefined) {
      // Validate pin code format
      const pinCodeRegex = /^\d{6}$/;
      if (!pinCodeRegex.test(RET_PIN_CODE)) {
        return res.status(400).json({
          success: false,
          message: 'Invalid pin code format'
        });
      }
      updateFields.push('RET_PIN_CODE = ?');
      updateValues.push(RET_PIN_CODE);
    }
    if (RET_EMAIL_ID !== undefined) {
      // Validate email format
      const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
      if (RET_EMAIL_ID && !emailRegex.test(RET_EMAIL_ID)) {
        return res.status(400).json({
          success: false,
          message: 'Invalid email format'
        });
      }
      updateFields.push('RET_EMAIL_ID = ?');
      updateValues.push(RET_EMAIL_ID);
    }
    
    // Handle shop photo upload (RET_PHOTO)
    if (req.uploadedFile) {
      updateFields.push('RET_PHOTO = ?');
      updateValues.push(req.uploadedFile.filename);
    }

    // Handle retail owner photo upload
    if (req.uploadedOwnerFile) {
      updateFields.push('RET_OWNER_PHOTO = ?');
      updateValues.push(req.uploadedOwnerFile.filename);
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
    if (RET_LAT !== undefined) {
      updateFields.push('RET_LAT = ?');
      updateValues.push(RET_LAT);
    }
    if (RET_LONG !== undefined) {
      updateFields.push('RET_LONG = ?');
      updateValues.push(RET_LONG);
    }
    if (RET_DEL_STATUS !== undefined) {
      updateFields.push('RET_DEL_STATUS = ?');
      updateValues.push(RET_DEL_STATUS);
    }
    if (SHOP_OPEN_STATUS !== undefined) {
      updateFields.push('SHOP_OPEN_STATUS = ?');
      updateValues.push(SHOP_OPEN_STATUS);
    }
    if (BARCODE_URL !== undefined) {
      updateFields.push('BARCODE_URL = ?');
      updateValues.push(BARCODE_URL);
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
    updateValues.push(req.user.USERNAME);

    // Add retailer ID for WHERE clause
    updateValues.push(retailerId);

    const updateQuery = `
      UPDATE retailer_info 
      SET ${updateFields.join(', ')}
      WHERE RET_ID = ?
    `;

    const [result] = await db.promise().query(updateQuery, updateValues);

    if (result.affectedRows === 0) {
      return res.status(404).json({
        success: false,
        message: 'Retailer not found'
      });
    }

    // Fetch updated retailer data
    const [updatedRetailer] = await db.promise().query(`
      SELECT * FROM retailer_info 
      WHERE RET_ID = ?
    `, [retailerId]);

    // Add photo URLs if photos exist
    const retailerData = updatedRetailer[0];
    if (retailerData.RET_PHOTO) {
      retailerData.RET_PHOTO_URL = publicMediaUrl(retailerData.RET_PHOTO, 'retailers/profiles');
    }
    if (retailerData.RET_OWNER_PHOTO) {
      retailerData.RET_OWNER_PHOTO_URL = publicMediaUrl(retailerData.RET_OWNER_PHOTO, 'retailers/profiles');
      retailerData.RET_OWNER_PHOTO = publicMediaUrl(retailerData.RET_OWNER_PHOTO, 'retailers/profiles') || retailerData.RET_OWNER_PHOTO;
    }

    res.json({
      success: true,
      message: 'Retailer updated successfully by admin',
      data: retailerData,
      uploadedFile: req.uploadedFile ? {
        filename: req.uploadedFile.filename,
        url: publicMediaUrl(req.uploadedFile.filename, 'retailers/profiles')
      } : null,
      uploadedOwnerFile: req.uploadedOwnerFile ? {
        filename: req.uploadedOwnerFile.filename,
        url: publicMediaUrl(req.uploadedOwnerFile.filename, 'retailers/profiles')
      } : null,
      updated_by: req.user.USERNAME,
      updated_fields: updateFields.length - 2 // Exclude UPDATED_DATE and UPDATED_BY from count
    });
  } catch (error) {
    console.error('Admin edit retailer error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating retailer',
      error: error.message
    });
  }
};

const getSingleRetailer = async (req, res) => {
  try {
    const { retailerId } = req.params;

    const [retailers] = await db.promise().query(
      `SELECT * FROM retailer_info WHERE RET_ID = ?`,
      [retailerId]
    );

    if (retailers.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Retailer not found'
      });
    }

    res.json({
      success: true,
      data: retailers[0]
    });
  } catch (error) {
    console.error('Get single retailer error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching retailer details',
      error: error.message
    });
  }
};

const resetRetailerPassword = async (req, res) => {
  try {
    const { retailerId } = req.params;
    const defaultPassword = '123456';

    const [retailers] = await db.promise().query(
      `SELECT RET_ID, RET_NAME, RET_SHOP_NAME, RET_MOBILE_NO
       FROM retailer_info
       WHERE RET_ID = ?
       LIMIT 1`,
      [retailerId]
    );

    if (retailers.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Retailer not found'
      });
    }

    const retailer = retailers[0];
    const mobile = String(retailer.RET_MOBILE_NO || '').replace(/[^\d]/g, '');
    if (!mobile) {
      return res.status(400).json({
        success: false,
        message: 'Retailer mobile number is missing'
      });
    }

    const [users] = await db.promise().query(
      `SELECT USER_ID, USERNAME, MOBILE, USER_TYPE, ISACTIVE
       FROM user_info
       WHERE MOBILE = ?
       LIMIT 1`,
      [mobile]
    );

    if (users.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Retailer login account not found for this mobile number'
      });
    }

    const hashedPassword = await bcrypt.hash(defaultPassword, 10);
    await db.promise().query(
      `UPDATE user_info
       SET PASSWORD = ?, UPDATED_DATE = NOW(), UPDATED_BY = ?
       WHERE USER_ID = ?`,
      [hashedPassword, req.user?.USERNAME || 'admin', users[0].USER_ID]
    );

    res.json({
      success: true,
      message: 'Retailer password reset to default successfully',
      data: {
        retailer_id: retailer.RET_ID,
        retailer_name: retailer.RET_NAME,
        shop_name: retailer.RET_SHOP_NAME,
        mobile: users[0].MOBILE,
        user_id: users[0].USER_ID,
        default_password: defaultPassword,
      }
    });
  } catch (error) {
    console.error('Reset retailer password error:', error);
    res.status(500).json({
      success: false,
      message: 'Error resetting retailer password',
      error: error.message
    });
  }
};

// Add admin search orders function
const searchOrders = async (req, res) => {
  try {
    const { query } = req.query;

    if (!query) {
      return res.status(400).json({
        success: false,
        message: 'Search query is required'
      });
    }

    // Search orders by order number or user mobile
    const [orders] = await db.promise().query(`
      SELECT DISTINCT
        co.CO_ID as ORDER_ID, 
        co.CO_NO as ORDER_NUMBER, 
        co.CO_CUST_CODE as USER_ID,
        co.CO_TOTAL_AMT as ORDER_TOTAL, 
        co.CO_STATUS as ORDER_STATUS, 
        co.CO_DELIVERY_ADDRESS as DELIVERY_ADDRESS,
        co.CO_DELIVERY_CITY as DELIVERY_CITY,
        co.CO_DELIVERY_STATE as DELIVERY_STATE,
        co.CO_PAYMENT_MODE as PAYMENT_METHOD,
        co.CREATED_DATE,
        co.CO_CUST_NAME as CUSTOMER_NAME,
        u.EMAIL as CUSTOMER_EMAIL,
        co.CO_CUST_MOBILE as CUSTOMER_MOBILE,
        r.RET_ID,
        r.RET_SHOP_NAME,
        r.RET_PHOTO,
        COUNT(cod.COD_ID) as TOTAL_ITEMS,
        SUM(cod.COD_QTY) as TOTAL_QUANTITY
      FROM cust_order co 
      LEFT JOIN user_info u ON co.CO_CUST_MOBILE = u.MOBILE
      LEFT JOIN retailer_info r ON r.RET_MOBILE_NO = co.CO_CUST_MOBILE AND r.RET_DEL_STATUS = 'active'
      LEFT JOIN cust_order_details cod ON co.CO_ID = cod.COD_CO_ID
      WHERE co.CO_NO LIKE ? 
         OR co.CO_CUST_MOBILE LIKE ?
      GROUP BY co.CO_ID
      ORDER BY 
        CASE 
          WHEN co.CO_NO = ? THEN 1
          WHEN co.CO_CUST_MOBILE = ? THEN 1
          WHEN co.CO_NO LIKE ? THEN 2
          WHEN co.CO_CUST_MOBILE LIKE ? THEN 2
          ELSE 3
        END,
        co.CREATED_DATE DESC
      LIMIT 50
    `, [`%${query}%`, `%${query}%`, query, query, `${query}%`, `${query}%`]);

    const mappedOrders = (await attachOrderItemTotals(orders)).map((order) => ({
      ...order,
      RET_PHOTO: publicMediaUrl(order.RET_PHOTO, 'retailers/profiles') || order.RET_PHOTO,
    }));
    res.json({
      success: true,
      data: mappedOrders,
      count: mappedOrders.length,
      filters: {
        query: query
      }
    });
  } catch (error) {
    console.error('Admin search orders error:', error);
    res.status(500).json({
      success: false,
      message: 'Error searching orders',
      error: error.message
    });
  }
};

// Fetch all users with USER_TYPE employee
const fetchEmployees = async (req, res) => {
  try {
    const [employees] = await db.promise().query(
      `SELECT USER_ID, USERNAME, EMAIL, MOBILE, CITY, PROVINCE, ADDRESS, PHOTO,
      CREATED_DATE, UPDATED_DATE, USER_TYPE, ISACTIVE 
      FROM user_info 
      WHERE USER_TYPE = 'employee' AND ISACTIVE = 'Y'
      ORDER BY CREATED_DATE DESC`
    );

    const employeesWithPhotos = employees.map((employee) => ({
      ...employee,
      photo_url: publicMediaUrl(employee.PHOTO, 'users/profiles') || null,
    }));

    res.status(200).json({
      success: true,
      data: employeesWithPhotos,
      message: 'Employees fetched successfully'
    });
  } catch (error) {
    console.error('Fetch employees error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching employees',
      error: error.message
    });
  }
};

// Fetch all orders created by a specific employee
const fetchEmployeeOrders = async (req, res) => {
  try {
    const { employeeId } = req.params;
    console.log(employeeId);
    // First verify if the user is an employee
    const [employee] = await db.promise().query(
      `SELECT USER_ID, USER_TYPE 
      FROM user_info 
      WHERE USER_ID = ? AND USER_TYPE = 'employee' AND ISACTIVE = 'Y'`,
      [employeeId]
    );

    if (employee.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Employee not found or inactive'
      });
    }

    // Fetch all orders created by the employee
    const [orders] = await db.promise().query(
      `SELECT co.CO_ID as ORDER_ID, co.CO_NO as ORDER_NUMBER, co.CO_CUST_CODE as USER_ID,
              co.CO_TOTAL_AMT as ORDER_TOTAL, co.CO_STATUS as ORDER_STATUS,
              co.CO_DELIVERY_ADDRESS as DELIVERY_ADDRESS, co.CO_DELIVERY_CITY as DELIVERY_CITY,
              co.CO_DELIVERY_STATE as DELIVERY_STATE, co.CO_DELIVERY_COUNTRY as DELIVERY_COUNTRY,
              co.CO_PINCODE as DELIVERY_PINCODE, co.CO_PAYMENT_MODE as PAYMENT_METHOD,
              co.CO_DELIVERY_NOTE as ORDER_NOTES, co.CO_IMAGE as PAYMENT_IMAGE,
              co.CREATED_DATE, co.UPDATED_DATE,
              co.CO_CUST_NAME as CUSTOMER_NAME, u.EMAIL as CUSTOMER_EMAIL, co.CO_CUST_MOBILE as CUSTOMER_MOBILE
      FROM cust_order co
      LEFT JOIN user_info u ON co.CO_CUST_MOBILE = u.MOBILE
      WHERE co.CREATED_BY = ?
      ORDER BY co.CREATED_DATE DESC`,
      [employeeId]
    );

    res.status(200).json({
      success: true,
      data: await attachOrderItemTotals(orders),
      message: 'Employee orders fetched successfully'
    });
  } catch (error) {
    console.error('Fetch employee orders error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching employee orders',
      error: error.message
    });
  }
};

const getRetailerByPhone = async (req, res) => {
  try {
    let { phone } = req.params;

    // Validate phone number
    if (!phone) {
      return res.status(400).json({
        success: false,
        message: 'Phone number is required'
      });
    }

    // Clean the phone number - remove +91 if present
    phone = phone.replace(/^\+91/, '');
    
    // Remove any spaces, dashes, or other non-numeric characters except +
    phone = phone.replace(/[^\d]/g, '');

    // Validate that we have a valid phone number after cleaning
    if (!phone || phone.length < 10) {
      return res.status(400).json({
        success: false,
        message: 'Invalid phone number format'
      });
    }

    // Get retailer details by phone number
    const [retailer] = await db.promise().query(
      `SELECT 
        RET_ID, RET_CODE, RET_TYPE, RET_NAME, RET_SHOP_NAME, RET_MOBILE_NO,
        RET_ADDRESS, RET_PIN_CODE, RET_EMAIL_ID, RET_PHOTO, RET_COUNTRY,
        RET_STATE, RET_CITY, RET_GST_NO, RET_LAT, RET_LONG, RET_DEL_STATUS,
        CREATED_DATE, UPDATED_DATE, CREATED_BY, UPDATED_BY, SHOP_OPEN_STATUS,
        BARCODE_URL
       FROM retailer_info 
       WHERE RET_MOBILE_NO = ?`,
      [phone]
    );

    if (retailer.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Retailer not found with this phone number'
      });
    }

    const retailerData = {
      ...retailer[0],
      RET_PHOTO: publicMediaUrl(retailer[0].RET_PHOTO, 'retailers/profiles') || retailer[0].RET_PHOTO,
      BARCODE_URL: publicMediaUrl(retailer[0].BARCODE_URL, 'retailers/qrcode') || retailer[0].BARCODE_URL,
    };

    res.json({
      success: true,
      data: retailerData
    });
  } catch (error) {
    console.error('Get retailer by phone error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching retailer details',
      error: error.message
    });
  }
};

// Add new customer creation functionality
const createCustomer = async (req, res) => {
  const connection = await db.promise().getConnection();
  
  try {
    await connection.beginTransaction();
    
    const {
      username,
      email,
      mobile,
      password = '123456', // Default password
      city,
      province,
      zip,
      address,
      storeName,
      // Address fields
      addressDetails,
      addressCity,
      addressState,
      addressCountry = 'India',
      addressPincode,
      landmark,
      addressType = 'Home',
      isDefaultAddress = true,
      // Retailer location fields
      lat,
      long
    } = req.body;

    // Validate required fields
    if (!username || !mobile) {
      await connection.rollback();
      return res.status(400).json({
        success: false,
        message: 'Username and mobile number are required'
      });
    }

    // Validate mobile number format
    const mobileRegex = /^[6-9]\d{9}$/;
    if (!mobileRegex.test(mobile)) {
      await connection.rollback();
      return res.status(400).json({
        success: false,
        message: 'Invalid mobile number format'
      });
    }

    // Check if user already exists
    const [existingUser] = await connection.query(
      'SELECT * FROM user_info WHERE EMAIL = ? OR MOBILE = ?',
      [email || `customer_${mobile}@shop.com`, mobile]
    );

    if (existingUser.length > 0) {
      await connection.rollback();
      return res.status(400).json({
        success: false,
        message: 'Customer already exists with this email or mobile number'
      });
    }

    // Hash password
    const hashedPassword = await bcrypt.hash(password, 10);
    const customerEmail = email || `customer_${mobile}@shop.com`;

    // Insert new customer
    const [userResult] = await connection.query(
      `INSERT INTO user_info (
        UL_ID, USERNAME, EMAIL, MOBILE, PASSWORD, CITY, PROVINCE, ZIP, ADDRESS, 
        CREATED_DATE, USER_TYPE, ISACTIVE, is_otp_verify, CREATED_BY
      ) VALUES (
        1, ?, ?, ?, ?, ?, ?, ?, ?, NOW(), 'customer', 'Y', 1, ?
      )`,
      [username, customerEmail, mobile, hashedPassword, city, province, zip, address, auditActor(req.user)]
    );

    const userId = userResult.insertId;

    // Create customer address if address details provided
    if (addressDetails || addressCity) {
      await connection.query(
        `INSERT INTO customer_address (
          USER_ID, ADDRESS, CITY, STATE, COUNTRY, PINCODE, LANDMARK, 
          ADDRESS_TYPE, IS_DEFAULT, DEL_STATUS, CREATED_DATE
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'N', NOW())`,
        [
          userId,
          addressDetails || address || 'Address not provided',
          addressCity || city || 'City not provided',
          addressState || province || 'State not provided',
          addressCountry,
          addressPincode || zip || '000000',
          landmark,
          addressType,
          isDefaultAddress ? 1 : 0
        ]
      );
    }

    // Auto-create retailer profile
    const [lastRetailer] = await connection.query(
      'SELECT RET_CODE FROM retailer_info ORDER BY RET_ID DESC LIMIT 1'
    );

    // Generate next retailer code
    let nextNumber = 1;
    if (lastRetailer.length > 0) {
      const lastCode = lastRetailer[0].RET_CODE;
      const lastNumber = parseInt(lastCode.replace('RET', ''));
      nextNumber = lastNumber + 1;
    }

    const retCode = `RET${nextNumber.toString().padStart(3, '0')}`;

    // Create QR code directory
    createDirectory(path.join(__dirname, '../../uploads/retailers/qrcode'));

    let qrFileName = null;
    try {
      // Generate QR code for the phone number
      qrFileName = `qr_${mobile}_${Date.now()}.png`;
      const qrPath = path.join(__dirname, '../../uploads/retailers/qrcode', qrFileName);
      
      // Convert phone to string and add country code
      const phoneWithCode = `+91${mobile.toString()}`;
      
      // Generate QR code
      await QRCode.toFile(qrPath, phoneWithCode, {
        errorCorrectionLevel: 'H',
        width: 500,
        margin: 1,
        color: {
          dark: '#000000',
          light: '#ffffff'
        }
      });
    } catch (qrError) {
      console.error('QR Code generation error:', qrError);
      // Continue without QR code if generation fails
    }

    // Insert retailer profile
    await connection.query(
      `INSERT INTO retailer_info (
        RET_CODE, RET_TYPE, RET_NAME, RET_SHOP_NAME, RET_MOBILE_NO, RET_ADDRESS, RET_PIN_CODE, 
        RET_EMAIL_ID, RET_PHOTO, RET_COUNTRY, RET_STATE, RET_CITY, 
        RET_LAT, RET_LONG, RET_DEL_STATUS, CREATED_DATE, UPDATED_DATE, 
        CREATED_BY, UPDATED_BY, BARCODE_URL
      ) VALUES (
        ?, 'Grocery', ?, ?, ?, ?, ?, ?, 'default-photo.jpg', ?, ?, ?, 
        ?, ?, 'active', NOW(), NOW(), ?, ?, ?
      )`,
      [
        retCode,
        username,
        storeName || username,
        mobile,
        addressDetails || address || 'Not provided',
        addressPincode || zip || 0,
        customerEmail,
        addressCountry,
        addressState || province || 'Not provided',
        addressCity || city || 'Not provided',
        lat || null,
        long || null,
        req.user.USERNAME,
        req.user.USERNAME,
        qrFileName ? `/uploads/retailers/qrcode/${qrFileName}` : null
      ]
    );

    await markLeadsConvertedByMobile(connection, mobile);
    await connection.commit();

    // Get created customer details
    const [customerDetails] = await connection.query(
      `SELECT u.*, r.RET_ID, r.RET_CODE, r.RET_TYPE 
       FROM user_info u 
       LEFT JOIN retailer_info r ON u.MOBILE = r.RET_MOBILE_NO 
       WHERE u.USER_ID = ?`,
      [userId]
    );

    // Get customer addresses
    const [addresses] = await connection.query(
      'SELECT * FROM customer_address WHERE USER_ID = ? AND DEL_STATUS = "N"',
      [userId]
    );

    res.status(201).json({
      success: true,
      message: 'Customer and retailer profile created successfully by admin',
      data: {
        customer: omitPassword(customerDetails[0]),
        addresses: addresses,
        createdBy: req.user.USERNAME,
        defaultPassword: password
      }
    });

  } catch (error) {
    await connection.rollback();
    console.error('Create customer error:', error);
    res.status(500).json({
      success: false,
      message: 'Error creating customer',
      error: error.message
    });
  } finally {
    connection.release();
  }
};

const createCustomerWithMultipleAddresses = async (req, res) => {
  const connection = await db.promise().getConnection();
  
  try {
    await connection.beginTransaction();
    
    const {
      username,
      email,
      mobile,
      password = '123456', // Default password
      city,
      province,
      zip,
      address,
      storeName,
      addresses = [], // Array of address objects
      // Retailer location fields
      lat,
      long
    } = req.body;

    // Validate required fields
    if (!username || !mobile) {
      await connection.rollback();
      return res.status(400).json({
        success: false,
        message: 'Username and mobile number are required'
      });
    }

    // Validate mobile number format
    const mobileRegex = /^[6-9]\d{9}$/;
    if (!mobileRegex.test(mobile)) {
      await connection.rollback();
      return res.status(400).json({
        success: false,
        message: 'Invalid mobile number format'
      });
    }

    // Check if user already exists
    const [existingUser] = await connection.query(
      'SELECT * FROM user_info WHERE EMAIL = ? OR MOBILE = ?',
      [email || `customer_${mobile}@shop.com`, mobile]
    );

    if (existingUser.length > 0) {
      await connection.rollback();
      return res.status(400).json({
        success: false,
        message: 'Customer already exists with this email or mobile number'
      });
    }

    // Hash password
    const hashedPassword = await bcrypt.hash(password, 10);
    const customerEmail = email || `customer_${mobile}@shop.com`;

    // Insert new customer
    const [userResult] = await connection.query(
      `INSERT INTO user_info (
        UL_ID, USERNAME, EMAIL, MOBILE, PASSWORD, CITY, PROVINCE, ZIP, ADDRESS, 
        CREATED_DATE, USER_TYPE, ISACTIVE, is_otp_verify, CREATED_BY
      ) VALUES (
        1, ?, ?, ?, ?, ?, ?, ?, ?, NOW(), 'customer', 'Y', 1, ?
      )`,
      [username, customerEmail, mobile, hashedPassword, city, province, zip, address, auditActor(req.user)]
    );

    const userId = userResult.insertId;

    // Create multiple addresses if provided
    if (addresses && addresses.length > 0) {
      for (let i = 0; i < addresses.length; i++) {
        const addr = addresses[i];
        await connection.query(
          `INSERT INTO customer_address (
            USER_ID, ADDRESS, CITY, STATE, COUNTRY, PINCODE, LANDMARK, 
            ADDRESS_TYPE, IS_DEFAULT, DEL_STATUS, CREATED_DATE
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'N', NOW())`,
          [
            userId,
            addr.address || 'Address not provided',
            addr.city || 'City not provided',
            addr.state || 'State not provided',
            addr.country || 'India',
            addr.pincode || '000000',
            addr.landmark,
            addr.addressType || 'Home',
            (i === 0 || addr.isDefault) ? 1 : 0 // First address or explicitly marked as default
          ]
        );
      }
    } else {
      // Create default address from basic info
      await connection.query(
        `INSERT INTO customer_address (
          USER_ID, ADDRESS, CITY, STATE, COUNTRY, PINCODE, LANDMARK, 
          ADDRESS_TYPE, IS_DEFAULT, DEL_STATUS, CREATED_DATE
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'N', NOW())`,
        [
          userId,
          address || 'Address not provided',
          city || 'City not provided',
          province || 'State not provided',
          'India',
          zip || '000000',
          null,
          'Home',
          1
        ]
      );
    }

    // Auto-create retailer profile (same as single address function)
    const [lastRetailer] = await connection.query(
      'SELECT RET_CODE FROM retailer_info ORDER BY RET_ID DESC LIMIT 1'
    );

    let nextNumber = 1;
    if (lastRetailer.length > 0) {
      const lastCode = lastRetailer[0].RET_CODE;
      const lastNumber = parseInt(lastCode.replace('RET', ''));
      nextNumber = lastNumber + 1;
    }

    const retCode = `RET${nextNumber.toString().padStart(3, '0')}`;

    // Create QR code directory
    createDirectory(path.join(__dirname, '../../uploads/retailers/qrcode'));

    let qrFileName = null;
    try {
      qrFileName = `qr_${mobile}_${Date.now()}.png`;
      const qrPath = path.join(__dirname, '../../uploads/retailers/qrcode', qrFileName);
      const phoneWithCode = `+91${mobile.toString()}`;
      
      await QRCode.toFile(qrPath, phoneWithCode, {
        errorCorrectionLevel: 'H',
        width: 500,
        margin: 1,
        color: {
          dark: '#000000',
          light: '#ffffff'
        }
      });
    } catch (qrError) {
      console.error('QR Code generation error:', qrError);
    }

    // Insert retailer profile
    await connection.query(
      `INSERT INTO retailer_info (
        RET_CODE, RET_TYPE, RET_NAME, RET_SHOP_NAME, RET_MOBILE_NO, RET_ADDRESS, RET_PIN_CODE, 
        RET_EMAIL_ID, RET_PHOTO, RET_COUNTRY, RET_STATE, RET_CITY, 
        RET_LAT, RET_LONG, RET_DEL_STATUS, CREATED_DATE, UPDATED_DATE, 
        CREATED_BY, UPDATED_BY, BARCODE_URL
      ) VALUES (
        ?, 'Grocery', ?, ?, ?, ?, ?, ?, 'default-photo.jpg', ?, ?, ?, 
        ?, ?, 'active', NOW(), NOW(), ?, ?, ?
      )`,
      [
        retCode,
        username,
        storeName || username,
        mobile,
        address || 'Not provided',
        zip || 0,
        customerEmail,
        'India',
        province || 'Not provided',
        city || 'Not provided',
        lat || null,
        long || null,
        req.user.USERNAME,
        req.user.USERNAME,
        qrFileName ? `/uploads/retailers/qrcode/${qrFileName}` : null
      ]
    );

    await markLeadsConvertedByMobile(connection, mobile);
    await connection.commit();

    // Get created customer details
    const [customerDetails] = await connection.query(
      `SELECT u.*, r.RET_ID, r.RET_CODE, r.RET_TYPE 
       FROM user_info u 
       LEFT JOIN retailer_info r ON u.MOBILE = r.RET_MOBILE_NO 
       WHERE u.USER_ID = ?`,
      [userId]
    );

    // Get customer addresses
    const [customerAddresses] = await connection.query(
      'SELECT * FROM customer_address WHERE USER_ID = ? AND DEL_STATUS = "N"',
      [userId]
    );

    res.status(201).json({
      success: true,
      message: 'Customer with multiple addresses and retailer profile created successfully by admin',
      data: {
        customer: omitPassword(customerDetails[0]),
        addresses: customerAddresses,
        createdBy: req.user.USERNAME,
        defaultPassword: password
      }
    });

  } catch (error) {
    await connection.rollback();
    console.error('Create customer with multiple addresses error:', error);
    res.status(500).json({
      success: false,
      message: 'Error creating customer with multiple addresses',
      error: error.message
    });
  } finally {
    connection.release();
  }
};

const getCustomerDetails = async (req, res) => {
  try {
    const { customerId } = req.params;

    // Get customer details with retailer info
    const [customerDetails] = await db.promise().query(
      `SELECT u.*, r.RET_ID, r.RET_CODE, r.RET_TYPE, r.RET_NAME as RETAILER_NAME,
              r.RET_ADDRESS as RETAILER_ADDRESS, r.RET_CITY as RETAILER_CITY,
              r.RET_STATE as RETAILER_STATE, r.RET_LAT, r.RET_LONG, r.BARCODE_URL
       FROM user_info u 
       LEFT JOIN retailer_info r ON u.MOBILE = r.RET_MOBILE_NO 
       WHERE u.USER_ID = ? AND u.ISACTIVE = 'Y'`,
      [customerId]
    );

    if (customerDetails.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Customer not found'
      });
    }

    // Get customer addresses
    const [addresses] = await db.promise().query(
      'SELECT * FROM customer_address WHERE USER_ID = ? AND DEL_STATUS = "N" ORDER BY IS_DEFAULT DESC, CREATED_DATE DESC',
      [customerId]
    );

    // Get customer order summary
    const [orderSummary] = await db.promise().query(
      `SELECT 
        COUNT(*) as total_orders,
        SUM(CASE WHEN CO_STATUS IN ('completed', 'delivered') THEN 1 ELSE 0 END) as completed_orders,
        SUM(CASE WHEN CO_STATUS = 'pending' THEN 1 ELSE 0 END) as pending_orders,
        SUM(CASE WHEN CO_STATUS = 'cancelled' THEN 1 ELSE 0 END) as cancelled_orders,
        SUM(CO_TOTAL_AMT) as total_order_value
       FROM cust_order 
       WHERE CO_CUST_MOBILE = ?`,
      [customerDetails[0].MOBILE]
    );

    res.json({
      success: true,
      message: 'Customer details fetched successfully',
      data: {
        customer: omitPassword(customerDetails[0]),
        addresses: addresses,
        orderSummary: orderSummary[0] || {
          total_orders: 0,
          completed_orders: 0,
          pending_orders: 0,
          cancelled_orders: 0,
          total_order_value: 0
        }
      }
    });

  } catch (error) {
    console.error('Get customer details error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching customer details',
      error: error.message
    });
  }
};

const searchCustomers = async (req, res) => {
  try {
    const { query, page = 1, limit = 10 } = req.query;
    const offset = (page - 1) * limit;

    if (!query) {
      return res.status(400).json({
        success: false,
        message: 'Search query is required'
      });
    }

    // Search customers by name, email, mobile, or address
    const [customers] = await db.promise().query(
      `SELECT u.USER_ID, u.USERNAME, u.EMAIL, u.MOBILE, u.CITY, u.PROVINCE, 
              u.ADDRESS, u.CREATED_DATE, u.USER_TYPE, u.ISACTIVE,
              r.RET_ID, r.RET_CODE, r.RET_TYPE, r.RET_NAME as RETAILER_NAME
       FROM user_info u 
       LEFT JOIN retailer_info r ON u.MOBILE = r.RET_MOBILE_NO 
       WHERE u.USER_TYPE = 'customer' 
       AND u.ISACTIVE = 'Y'
       AND (
         u.USERNAME LIKE ? OR 
         u.EMAIL LIKE ? OR 
         u.MOBILE LIKE ? OR 
         u.CITY LIKE ? OR 
         u.ADDRESS LIKE ?
       )
       ORDER BY u.CREATED_DATE DESC
       LIMIT ? OFFSET ?`,
      [
        `%${query}%`, `%${query}%`, `%${query}%`, `%${query}%`, `%${query}%`,
        parseInt(limit), offset
      ]
    );

    // Get total count for pagination
    const [countResult] = await db.promise().query(
      `SELECT COUNT(*) as total
       FROM user_info u 
       WHERE u.USER_TYPE = 'customer' 
       AND u.ISACTIVE = 'Y'
       AND (
         u.USERNAME LIKE ? OR 
         u.EMAIL LIKE ? OR 
         u.MOBILE LIKE ? OR 
         u.CITY LIKE ? OR 
         u.ADDRESS LIKE ?
       )`,
      [`%${query}%`, `%${query}%`, `%${query}%`, `%${query}%`, `%${query}%`]
    );

    const totalCustomers = countResult[0].total;
    const totalPages = Math.ceil(totalCustomers / limit);

    res.json({
      success: true,
      message: 'Customers search completed',
      data: {
        customers: customers,
        pagination: {
          currentPage: parseInt(page),
          totalPages: totalPages,
          totalCustomers: totalCustomers,
          limit: parseInt(limit),
          hasNext: page < totalPages,
          hasPrev: page > 1
        },
        searchQuery: query
      }
    });

  } catch (error) {
    console.error('Search customers error:', error);
    res.status(500).json({
      success: false,
      message: 'Error searching customers',
      error: error.message
    });
  }
};

// ===== User Management APIs (Employee & Admin Creation) =====

// Create Employee User by Admin
const createEmployeeUser = async (req, res) => {
  try {
    const {
      username,
      email,
      mobile,
      password = '123456', // Default password
      city,
      province,
      zip,
      address,
      photo = null,
      fcmToken = null,
      ulId = 2 // Default user level for employees
    } = req.body;

    // Validate required fields
    if (!username || !email || !mobile) {
      return res.status(400).json({
        success: false,
        message: 'Username, email, and mobile number are required'
      });
    }

    // Validate mobile number format
    const mobileRegex = /^[6-9]\d{9}$/;
    if (!mobileRegex.test(mobile)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid mobile number format'
      });
    }

    // Validate email format
    const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
    if (!emailRegex.test(email)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid email format'
      });
    }

    // Check if user already exists
    const [existingUser] = await db.promise().query(
      'SELECT * FROM user_info WHERE EMAIL = ? OR MOBILE = ?',
      [email, mobile]
    );

    if (existingUser.length > 0) {
      return res.status(400).json({
        success: false,
        message: 'User already exists with this email or mobile number'
      });
    }

    // Hash password
    const hashedPassword = await bcrypt.hash(password, 10);

    // Insert new employee user
    const [userResult] = await db.promise().query(
      `INSERT INTO user_info (
        UL_ID, USERNAME, EMAIL, MOBILE, PASSWORD, CITY, PROVINCE, ZIP, ADDRESS, 
        PHOTO, FCM_TOKEN, CREATED_DATE, CREATED_BY, UPDATED_DATE, UPDATED_BY, 
        USER_TYPE, ISACTIVE, is_otp_verify
      ) VALUES (
        ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NOW(), ?, NOW(), ?, 'employee', 'Y', 1
      )`,
      [
        ulId, username, email, mobile, hashedPassword, city, province, zip, address,
        photo, fcmToken, auditActor(req.user), auditActor(req.user)
      ]
    );

    const userId = userResult.insertId;

    // Get created user details (excluding password)
    const [createdUser] = await db.promise().query(
      `SELECT USER_ID, UL_ID, USERNAME, EMAIL, MOBILE, CITY, PROVINCE, ZIP, 
              ADDRESS, PHOTO, FCM_TOKEN, CREATED_DATE, CREATED_BY, UPDATED_DATE, 
              UPDATED_BY, USER_TYPE, ISACTIVE, is_otp_verify
       FROM user_info WHERE USER_ID = ?`,
      [userId]
    );

    res.status(201).json({
      success: true,
      message: 'Employee user created successfully by admin',
      data: {
        user: createdUser[0],
        createdBy: req.user.USERNAME,
        defaultPassword: password,
        userType: 'employee'
      }
    });

  } catch (error) {
    console.error('Create employee user error:', error);
    res.status(500).json({
      success: false,
      message: 'Error creating employee user',
      error: error.message
    });
  }
};

// Create Admin User by Admin
const createAdminUser = async (req, res) => {
  try {
    const {
      username,
      email,
      mobile,
      password = '123456', // Default password
      city,
      province,
      zip,
      address,
      photo = null,
      fcmToken = null,
      ulId = 3 // Default user level for admins
    } = req.body;

    // Validate required fields
    if (!username || !email || !mobile) {
      return res.status(400).json({
        success: false,
        message: 'Username, email, and mobile number are required'
      });
    }

    // Validate mobile number format
    const mobileRegex = /^[6-9]\d{9}$/;
    if (!mobileRegex.test(mobile)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid mobile number format'
      });
    }

    // Validate email format
    const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
    if (!emailRegex.test(email)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid email format'
      });
    }

    // Check if user already exists
    const [existingUser] = await db.promise().query(
      'SELECT * FROM user_info WHERE EMAIL = ? OR MOBILE = ?',
      [email, mobile]
    );

    if (existingUser.length > 0) {
      return res.status(400).json({
        success: false,
        message: 'User already exists with this email or mobile number'
      });
    }

    // Hash password
    const hashedPassword = await bcrypt.hash(password, 10);

    // Insert new admin user
    const [userResult] = await db.promise().query(
      `INSERT INTO user_info (
        UL_ID, USERNAME, EMAIL, MOBILE, PASSWORD, CITY, PROVINCE, ZIP, ADDRESS, 
        PHOTO, FCM_TOKEN, CREATED_DATE, CREATED_BY, UPDATED_DATE, UPDATED_BY, 
        USER_TYPE, ISACTIVE, is_otp_verify
      ) VALUES (
        ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NOW(), ?, NOW(), ?, 'admin', 'Y', 1
      )`,
      [
        ulId, username, email, mobile, hashedPassword, city, province, zip, address,
        photo, fcmToken, auditActor(req.user), auditActor(req.user)
      ]
    );

    const userId = userResult.insertId;

    // Get created user details (excluding password)
    const [createdUser] = await db.promise().query(
      `SELECT USER_ID, UL_ID, USERNAME, EMAIL, MOBILE, CITY, PROVINCE, ZIP, 
              ADDRESS, PHOTO, FCM_TOKEN, CREATED_DATE, CREATED_BY, UPDATED_DATE, 
              UPDATED_BY, USER_TYPE, ISACTIVE, is_otp_verify
       FROM user_info WHERE USER_ID = ?`,
      [userId]
    );

    res.status(201).json({
      success: true,
      message: 'Admin user created successfully by admin',
      data: {
        user: createdUser[0],
        createdBy: req.user.USERNAME,
        defaultPassword: password,
        userType: 'admin'
      }
    });

  } catch (error) {
    console.error('Create admin user error:', error);
    res.status(500).json({
      success: false,
      message: 'Error creating admin user',
      error: error.message
    });
  }
};

// Get User Details (Admin/Employee) by Admin
const getUserDetails = async (req, res) => {
  try {
    const { userId } = req.params;

    // Get user details
    const [userDetails] = await db.promise().query(
      `SELECT USER_ID, UL_ID, USERNAME, EMAIL, MOBILE, CITY, PROVINCE, ZIP, 
              ADDRESS, PHOTO, FCM_TOKEN, CREATED_DATE, CREATED_BY, UPDATED_DATE, 
              UPDATED_BY, USER_TYPE, ISACTIVE, is_otp_verify
       FROM user_info 
       WHERE USER_ID = ? AND USER_TYPE IN ('admin', 'employee')`,
      [userId]
    );

    if (userDetails.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'User not found or not an admin/employee'
      });
    }

    const user = userDetails[0];
    user.photo_url = publicMediaUrl(user.PHOTO, 'users/profiles') || null;

    // Get additional statistics for employees (best-effort; never block details)
    let employeeStats = null;
    if (user.USER_TYPE === 'employee') {
      try {
        const [orderStats] = await db.promise().query(
          `SELECT 
            COUNT(CASE WHEN CO_TYPE = 'employee' THEN 1 END) as orders_created,
            SUM(CASE WHEN CO_TYPE = 'employee' THEN CO_TOTAL_AMT ELSE 0 END) as total_sales_value
           FROM cust_order 
           WHERE CREATED_BY = ? OR CREATED_BY = ?`,
          [user.USER_ID, user.USERNAME]
        );

        const [dwrStats] = await db.promise().query(
          `SELECT 
            COUNT(*) as total_dwr_entries,
            COUNT(CASE WHEN DWR_STATUS = 'approved' THEN 1 END) as completed_days
           FROM dwr_detail 
           WHERE DWR_EMP_ID = ? AND DEL_STATUS = 0`,
          [userId]
        );

        employeeStats = {
          orders_created: orderStats[0]?.orders_created || 0,
          total_sales_value: Number(orderStats[0]?.total_sales_value) || 0,
          total_dwr_entries: dwrStats[0]?.total_dwr_entries || 0,
          completed_days: dwrStats[0]?.completed_days || 0
        };
      } catch (statsError) {
        console.error('Employee stats error:', statsError);
        employeeStats = {
          orders_created: 0,
          total_sales_value: 0,
          total_dwr_entries: 0,
          completed_days: 0
        };
      }
    }

    res.json({
      success: true,
      message: 'User details fetched successfully',
      data: {
        user: user,
        employeeStats: employeeStats
      }
    });

  } catch (error) {
    console.error('Get user details error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching user details',
      error: error.message
    });
  }
};

// Search Admin/Employee Users (empty query returns full admin/employee list)
const searchAdminEmployeeUsers = async (req, res) => {
  try {
    const { query = '', userType, isActive, page = 1, limit = 10 } = req.query;
    const pageNum = parseInt(page, 10) || 1;
    const limitNum = parseInt(limit, 10) || 10;
    const offset = (pageNum - 1) * limitNum;
    const searchTerm = String(query).trim();

    // Build WHERE clause for user type filter
    let userTypeFilter = '';
    const queryParams = [];
    
    if (userType && ['admin', 'employee'].includes(userType)) {
      userTypeFilter = 'AND u.USER_TYPE = ?';
      queryParams.push(userType);
    } else {
      userTypeFilter = 'AND u.USER_TYPE IN (?, ?)';
      queryParams.push('admin', 'employee');
    }

    let statusFilter = '';
    if (isActive && ['Y', 'N'].includes(String(isActive).toUpperCase())) {
      statusFilter = 'AND u.ISACTIVE = ?';
      queryParams.push(String(isActive).toUpperCase());
    }

    let searchFilter = '';
    const searchParams = [];
    if (searchTerm) {
      searchFilter = `AND (
         u.USERNAME LIKE ? OR 
         u.EMAIL LIKE ? OR 
         u.MOBILE LIKE ? OR 
         u.CITY LIKE ? OR 
         u.ADDRESS LIKE ?
       )`;
      const pattern = `%${searchTerm}%`;
      searchParams.push(pattern, pattern, pattern, pattern, pattern);
    }

    const [users] = await db.promise().query(
      `SELECT u.USER_ID, u.UL_ID, u.USERNAME, u.EMAIL, u.MOBILE, u.CITY, 
              u.PROVINCE, u.ZIP, u.ADDRESS, u.PHOTO, u.CREATED_DATE, u.UPDATED_DATE,
              u.USER_TYPE, u.ISACTIVE, u.CREATED_BY, u.UPDATED_BY, u.is_otp_verify
       FROM user_info u 
       WHERE 1 = 1
       ${userTypeFilter}
       ${statusFilter}
       ${searchFilter}
       ORDER BY u.CREATED_DATE DESC
       LIMIT ? OFFSET ?`,
      [...queryParams, ...searchParams, limitNum, offset]
    );

    // Get total count for pagination
    const [countResult] = await db.promise().query(
      `SELECT COUNT(*) as total
       FROM user_info u 
       WHERE 1 = 1
       ${userTypeFilter}
       ${statusFilter}
       ${searchFilter}`,
      [...queryParams, ...searchParams]
    );

    const totalUsers = countResult[0].total;
    const totalPages = Math.max(1, Math.ceil(totalUsers / limitNum));
    const usersWithPhotos = users.map((user) => ({
      ...user,
      photo_url: publicMediaUrl(user.PHOTO, 'users/profiles') || null,
    }));

    res.json({
      success: true,
      message: searchTerm
        ? 'Admin/Employee users search completed'
        : 'Admin/Employee users fetched successfully',
      data: {
        users: usersWithPhotos,
        pagination: {
          currentPage: pageNum,
          totalPages: totalPages,
          totalUsers: totalUsers,
          limit: limitNum,
          hasNext: pageNum < totalPages,
          hasPrev: pageNum > 1
        },
        searchQuery: searchTerm,
        userTypeFilter: userType || 'all'
      }
    });

  } catch (error) {
    console.error('Search admin/employee users error:', error);
    res.status(500).json({
      success: false,
      message: 'Error searching admin/employee users',
      error: error.message
    });
  }
};

// Update User Status (Activate/Deactivate)
const updateUserStatus = async (req, res) => {
  try {
    const { userId } = req.params;
    const { isActive } = req.body;

    // Validate isActive field
    if (isActive === undefined || !['Y', 'N'].includes(isActive)) {
      return res.status(400).json({
        success: false,
        message: 'isActive field is required and must be Y or N'
      });
    }

    // Check if user exists and is admin/employee
    const [existingUser] = await db.promise().query(
      'SELECT USER_ID, USERNAME, USER_TYPE FROM user_info WHERE USER_ID = ? AND USER_TYPE IN (?, ?)',
      [userId, 'admin', 'employee']
    );

    if (existingUser.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'User not found or not an admin/employee'
      });
    }

    // Prevent deactivating self
    if (req.user.USER_ID == userId && isActive === 'N') {
      return res.status(400).json({
        success: false,
        message: 'You cannot deactivate your own account'
      });
    }

    // Update user status
    await db.promise().query(
      'UPDATE user_info SET ISACTIVE = ?, UPDATED_DATE = NOW(), UPDATED_BY = ? WHERE USER_ID = ?',
      [isActive, auditActor(req.user), userId]
    );

    // Get updated user details
    const [updatedUser] = await db.promise().query(
      `SELECT USER_ID, USERNAME, EMAIL, MOBILE, USER_TYPE, ISACTIVE, UPDATED_DATE
       FROM user_info WHERE USER_ID = ?`,
      [userId]
    );

    res.json({
      success: true,
      message: `User ${isActive === 'Y' ? 'activated' : 'deactivated'} successfully`,
      data: {
        user: updatedUser[0],
        updatedBy: req.user.USERNAME
      }
    });

  } catch (error) {
    console.error('Update user status error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating user status',
      error: error.message
    });
  }
};

// Get Employee DWR Details by Admin
const getEmployeeDwrDetails = async (req, res) => {
  try {
    const { userId } = req.params;
    const { date, page = 1, limit = 10 } = req.query;
    const offset = (page - 1) * limit;

    // Validate that the user_id is for an employee
    const [employeeCheck] = await db.promise().query(
      'SELECT USER_ID, USERNAME, USER_TYPE FROM user_info WHERE USER_ID = ? AND USER_TYPE = ? AND ISACTIVE = ?',
      [userId, 'employee', 'Y']
    );

    if (employeeCheck.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Employee not found or not active'
      });
    }

    const employee = employeeCheck[0];

    // Build date filter - limit to last 30 days
    let dateFilter = 'AND DWR_DATE >= DATE_SUB(CURDATE(), INTERVAL 30 DAY)';
    const queryParams = [userId];
    
    if (date) {
      // Validate date format (YYYY-MM-DD)
      const dateRegex = /^\d{4}-\d{2}-\d{2}$/;
      if (!dateRegex.test(date)) {
        return res.status(400).json({
          success: false,
          message: 'Invalid date format. Use YYYY-MM-DD format'
        });
      }
      
      // Check if requested date is within last 30 days
      const requestedDate = new Date(date);
      const fourteenDaysAgo = new Date();
      fourteenDaysAgo.setDate(fourteenDaysAgo.getDate() - 30);
      
      if (requestedDate < fourteenDaysAgo) {
        return res.status(400).json({
          success: false,
          message: 'Date filter is limited to last 30 days only'
        });
      }
      
      dateFilter = 'AND DATE(DWR_DATE) = ? AND DWR_DATE >= DATE_SUB(CURDATE(), INTERVAL 30 DAY)';
      queryParams.push(date);
    }

    // Get DWR details with pagination and join with sta_master for station names
    const [dwrData] = await db.promise().query(
      `SELECT 
        d.DWR_ID, d.DWR_EMP_ID, d.DWR_NO, d.DWR_DATE, d.DWR_STATUS, d.DWR_EXPENSES,
        d.DWR_EXPENSE_STATUS, d.DWR_START_STA, d.DWR_END_STA, d.DWR_START_LOC, d.DWR_END_LOC, 
        d.DWR_REMARKS, d.DWR_ADMIN_REMARKS, d.DWR_SUBMIT, d.DEL_STATUS, d.LAST_USER, d.TIME_STAMP,
        DATE(d.DWR_DATE) as work_date,
        DATE(d.DWR_SUBMIT) as start_time,
        DATE(d.TIME_STAMP) as end_time,
        TIME(d.DWR_SUBMIT) as start_time_only,
        TIME(d.TIME_STAMP) as end_time_only,
        start_sta.STA_NAME as start_station_name,
        end_sta.STA_NAME as end_station_name
      FROM dwr_detail d
      LEFT JOIN sta_master start_sta ON d.DWR_START_STA = start_sta.STA_ID AND start_sta.DEL_STATUS = 0
      LEFT JOIN sta_master end_sta ON d.DWR_END_STA = end_sta.STA_ID AND end_sta.DEL_STATUS = 0
      WHERE d.DWR_EMP_ID = ? AND d.DEL_STATUS = 0
      ${dateFilter}
      ORDER BY d.DWR_DATE DESC, d.DWR_ID DESC
      LIMIT ? OFFSET ?`,
      [...queryParams, parseInt(limit), offset]
    );

    // Get total count for pagination (with 30-day limit)
    const [countResult] = await db.promise().query(
      `SELECT COUNT(*) as total
       FROM dwr_detail d
       WHERE d.DWR_EMP_ID = ? AND d.DEL_STATUS = 0
       ${dateFilter}`,
      queryParams
    );

    const totalRecords = countResult[0].total;
    const totalPages = Math.ceil(totalRecords / limit);

    // Get summary statistics (with 30-day limit)
    const [summaryStats] = await db.promise().query(
      `SELECT 
        COUNT(*) as total_dwr_entries,
        COUNT(CASE WHEN d.DWR_STATUS = 'approved' THEN 1 END) as completed_days,
        COUNT(CASE WHEN d.DWR_STATUS = 'Draft' THEN 1 END) as draft_days,
        SUM(CASE WHEN d.DWR_EXPENSES IS NOT NULL THEN d.DWR_EXPENSES ELSE 0 END) as total_expenses,
        MIN(d.DWR_DATE) as first_work_date,
        MAX(d.DWR_DATE) as last_work_date
      FROM dwr_detail d
      WHERE d.DWR_EMP_ID = ? AND d.DEL_STATUS = 0
      ${dateFilter}`,
      queryParams
    );

    const summary = summaryStats[0];

    // Format the DWR data for better readability
    const formattedDwrData = dwrData.map(record => ({
      dwr_id: record.DWR_ID,
      dwr_number: record.DWR_NO,
      work_date: record.work_date,
      status: record.DWR_STATUS,
      day_start: {
        station_id: record.DWR_START_STA,
        station_name: record.start_station_name || 'Station not found',
        location: record.DWR_START_LOC,
        time: record.start_time_only,
        full_timestamp: record.DWR_SUBMIT
      },
      day_end: {
        station_id: record.DWR_END_STA,
        station_name: record.end_station_name || (record.DWR_END_STA ? 'Station not found' : null),
        location: record.DWR_END_LOC,
        time: record.end_time_only,
        full_timestamp: record.TIME_STAMP
      },
      expenses: record.DWR_EXPENSES || 0,
      expense_status: record.DWR_EXPENSE_STATUS || 'pending',
      remarks: record.DWR_REMARKS || '',
      admin_remarks: record.DWR_ADMIN_REMARKS || '',
      last_updated_by: record.LAST_USER,
      is_completed: String(record.DWR_STATUS || '').toLowerCase() === 'approved'
    }));

    res.json({
      success: true,
      message: 'Employee DWR details fetched successfully (Last 30 days)',
      data: {
        employee: {
          user_id: employee.USER_ID,
          username: employee.USERNAME,
          user_type: employee.USER_TYPE
        },
        dwr_records: formattedDwrData,
        summary: {
          total_dwr_entries: summary.total_dwr_entries,
          completed_days: summary.completed_days,
          draft_days: summary.draft_days,
          total_expenses: summary.total_expenses,
          first_work_date: summary.first_work_date,
          last_work_date: summary.last_work_date,
          completion_rate: summary.total_dwr_entries > 0 
            ? Math.round((summary.completed_days / summary.total_dwr_entries) * 100) 
            : 0
        },
        pagination: {
          currentPage: parseInt(page),
          totalPages: totalPages,
          totalRecords: totalRecords,
          limit: parseInt(limit),
          hasNext: page < totalPages,
          hasPrev: page > 1
        },
        filters: {
          date_filter: date || null,
          employee_id: userId,
          data_limit: 'Last 30 days only'
        }
      }
    });

  } catch (error) {
    console.error('Get employee DWR details error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching employee DWR details',
      error: error.message
    });
  }
};

const getEmployeeDwrRecord = async (req, res) => {
  try {
    const { dwrId } = req.params;

    const [dwrRows] = await db.promise().query(
      `SELECT 
        d.DWR_ID, d.DWR_EMP_ID, d.DWR_NO, d.DWR_DATE, d.DWR_STATUS, d.DWR_EXPENSES,
        d.DWR_EXPENSE_STATUS, d.DWR_START_STA, d.DWR_END_STA, d.DWR_START_LOC, d.DWR_END_LOC,
        d.DWR_REMARKS, d.DWR_ADMIN_REMARKS, d.DWR_APP_BY, d.DWR_APP_DATE,
        d.DWR_SUBMIT, d.DEL_STATUS, d.LAST_USER, d.TIME_STAMP,
        DATE(d.DWR_DATE) as work_date,
        TIME(d.DWR_SUBMIT) as start_time_only,
        TIME(d.TIME_STAMP) as end_time_only,
        start_sta.STA_NAME as start_station_name,
        end_sta.STA_NAME as end_station_name,
        u.USERNAME as employee_name, u.EMAIL as employee_email, u.MOBILE as employee_mobile, u.PHOTO as employee_photo
      FROM dwr_detail d
      LEFT JOIN sta_master start_sta ON d.DWR_START_STA = start_sta.STA_ID AND start_sta.DEL_STATUS = 0
      LEFT JOIN sta_master end_sta ON d.DWR_END_STA = end_sta.STA_ID AND end_sta.DEL_STATUS = 0
      LEFT JOIN user_info u ON u.USER_ID = d.DWR_EMP_ID
      WHERE d.DWR_ID = ? AND d.DEL_STATUS = 0
      LIMIT 1`,
      [dwrId]
    );

    if (dwrRows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'DSR record not found'
      });
    }

    const record = dwrRows[0];
    const workDate = record.work_date;
    const employeeId = String(record.DWR_EMP_ID);

    // Prefer orders linked through cdwr_detail; fall back to employee orders on that date
    const [linkedOrderIds] = await db.promise().query(
      `SELECT DISTINCT CDWR_CUST_ORDER_ID as ORDER_ID
       FROM cdwr_detail
       WHERE CDWR_VDWR_ID = ? AND DEL_STATUS = '0' AND CDWR_CUST_ORDER_ID IS NOT NULL`,
      [dwrId]
    );

    let orders = [];
    if (linkedOrderIds.length > 0) {
      const ids = linkedOrderIds.map((row) => row.ORDER_ID);
      const [orderRows] = await db.promise().query(
        `SELECT co.CO_ID as ORDER_ID, co.CO_NO as ORDER_NUMBER, co.CO_CUST_CODE as USER_ID,
                co.CO_TOTAL_AMT as ORDER_TOTAL, co.CO_STATUS as ORDER_STATUS,
                co.CO_DELIVERY_ADDRESS as DELIVERY_ADDRESS, co.CO_PAYMENT_MODE as PAYMENT_METHOD,
                co.CREATED_DATE, co.UPDATED_DATE,
                co.CO_CUST_NAME as CUSTOMER_NAME, co.CO_CUST_MOBILE as CUSTOMER_MOBILE
         FROM cust_order co
         WHERE co.CO_ID IN (?)
         ORDER BY co.CREATED_DATE DESC`,
        [ids]
      );
      orders = orderRows;
    } else {
      const [orderRows] = await db.promise().query(
        `SELECT co.CO_ID as ORDER_ID, co.CO_NO as ORDER_NUMBER, co.CO_CUST_CODE as USER_ID,
                co.CO_TOTAL_AMT as ORDER_TOTAL, co.CO_STATUS as ORDER_STATUS,
                co.CO_DELIVERY_ADDRESS as DELIVERY_ADDRESS, co.CO_PAYMENT_MODE as PAYMENT_METHOD,
                co.CREATED_DATE, co.UPDATED_DATE,
                co.CO_CUST_NAME as CUSTOMER_NAME, co.CO_CUST_MOBILE as CUSTOMER_MOBILE
         FROM cust_order co
         WHERE co.CREATED_BY = ? AND DATE(co.CREATED_DATE) = ?
         ORDER BY co.CREATED_DATE DESC`,
        [employeeId, workDate]
      );
      orders = orderRows;
    }

    orders = await attachOrderItemTotals(orders);

    const salesSummary = {
      total_orders: orders.length,
      total_sales: orders.reduce((sum, order) => sum + (Number(order.ORDER_TOTAL) || 0), 0),
      confirmed_orders: orders.filter((o) => ['confirmed', 'processing', 'shipped', 'delivered'].includes(String(o.ORDER_STATUS || '').toLowerCase())).length,
      pending_orders: orders.filter((o) => String(o.ORDER_STATUS || '').toLowerCase() === 'pending').length,
      cancelled_orders: orders.filter((o) => String(o.ORDER_STATUS || '').toLowerCase() === 'cancelled').length,
      delivered_orders: orders.filter((o) => String(o.ORDER_STATUS || '').toLowerCase() === 'delivered').length,
    };

    res.json({
      success: true,
      message: 'DSR details fetched successfully',
      data: {
        dsr: {
          dwr_id: record.DWR_ID,
          dwr_number: record.DWR_NO,
          work_date: record.work_date,
          status: record.DWR_STATUS,
          expenses: Number(record.DWR_EXPENSES) || 0,
          expense_status: record.DWR_EXPENSE_STATUS || 'pending',
          remarks: record.DWR_REMARKS || '',
          admin_remarks: record.DWR_ADMIN_REMARKS || '',
          approved_by: record.DWR_APP_BY || null,
          approved_date: record.DWR_APP_DATE || null,
          day_start: {
            station_id: record.DWR_START_STA,
            station_name: record.start_station_name || 'Station not found',
            location: record.DWR_START_LOC,
            time: record.start_time_only,
            full_timestamp: record.DWR_SUBMIT
          },
          day_end: {
            station_id: record.DWR_END_STA,
            station_name: record.end_station_name || (record.DWR_END_STA ? 'Station not found' : null),
            location: record.DWR_END_LOC,
            time: record.end_time_only,
            full_timestamp: record.TIME_STAMP
          },
          last_updated_by: record.LAST_USER,
        },
        employee: {
          user_id: record.DWR_EMP_ID,
          username: record.employee_name,
          email: record.employee_email,
          mobile: record.employee_mobile,
          photo: publicMediaUrl(record.employee_photo, 'users/profiles') || record.employee_photo,
        },
        sales_summary: salesSummary,
        orders,
      }
    });
  } catch (error) {
    console.error('Get employee DSR record error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching DSR details',
      error: error.message
    });
  }
};

const updateEmployeeDwrRecord = async (req, res) => {
  try {
    const { dwrId } = req.params;
    const {
      status,
      admin_remarks,
      expenses,
      expense_status,
    } = req.body;

    const [existingRows] = await db.promise().query(
      `SELECT DWR_ID, DWR_STATUS, DWR_EXPENSES, DWR_EXPENSE_STATUS, DWR_ADMIN_REMARKS
       FROM dwr_detail WHERE DWR_ID = ? AND DEL_STATUS = 0 LIMIT 1`,
      [dwrId]
    );

    if (existingRows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'DSR record not found'
      });
    }

    const existing = existingRows[0];
    const updates = [];
    const params = [];

    const currentDsrStatus = String(existing.DWR_STATUS || '').toLowerCase();
    const currentExpenseStatus = String(existing.DWR_EXPENSE_STATUS || 'pending').toLowerCase();

    let nextDsrStatus = currentDsrStatus;
    let nextExpenseStatus = currentExpenseStatus;
    let statusProvided = false;
    let expenseStatusProvided = false;

    if (status !== undefined && status !== null && String(status).trim() !== '') {
      nextDsrStatus = String(status).toLowerCase();
      statusProvided = true;
      const validStatuses = ['pending', 'approved', 'rejected', 'draft'];
      if (!validStatuses.includes(nextDsrStatus)) {
        return res.status(400).json({
          success: false,
          message: 'Invalid DSR status. Valid values: ' + validStatuses.join(', ')
        });
      }
    }

    if (expense_status !== undefined && expense_status !== null && String(expense_status).trim() !== '') {
      nextExpenseStatus = String(expense_status).toLowerCase();
      expenseStatusProvided = true;
      const validExpenseStatuses = ['pending', 'approved', 'rejected'];
      if (!validExpenseStatuses.includes(nextExpenseStatus)) {
        return res.status(400).json({
          success: false,
          message: 'Invalid expense status. Valid values: ' + validExpenseStatuses.join(', ')
        });
      }
    }

    // DSR can be approved only after expenses are approved
    if (statusProvided && nextDsrStatus === 'approved' && nextExpenseStatus !== 'approved') {
      return res.status(400).json({
        success: false,
        message: 'Approve the daily expenses before approving the DSR'
      });
    }

    // Approved DSR always keeps expense approved (cannot move expense back to pending/rejected)
    if (nextDsrStatus === 'approved') {
      nextExpenseStatus = 'approved';
    }

    // If DSR is already approved, expense cannot be pending/rejected unless DSR is also moved away from approved
    if (
      currentDsrStatus === 'approved' &&
      (!statusProvided || nextDsrStatus === 'approved') &&
      expenseStatusProvided &&
      nextExpenseStatus !== 'approved'
    ) {
      return res.status(400).json({
        success: false,
        message: 'Daily expenses cannot be pending or rejected while the DSR is approved'
      });
    }

    if (statusProvided) {
      updates.push('DWR_STATUS = ?');
      params.push(nextDsrStatus === 'draft' ? 'Draft' : nextDsrStatus);
    }

    if (admin_remarks !== undefined) {
      updates.push('DWR_ADMIN_REMARKS = ?');
      params.push(admin_remarks == null ? null : String(admin_remarks));
    }

    if (expenses !== undefined && expenses !== null && String(expenses).trim() !== '') {
      const amount = Number(expenses);
      if (Number.isNaN(amount) || amount < 0) {
        return res.status(400).json({
          success: false,
          message: 'Invalid expense amount'
        });
      }
      updates.push('DWR_EXPENSES = ?');
      params.push(amount);
    }

    if (expenseStatusProvided || (statusProvided && nextDsrStatus === 'approved')) {
      updates.push('DWR_EXPENSE_STATUS = ?');
      params.push(nextExpenseStatus);
    }

    if (statusProvided && nextDsrStatus === 'approved') {
      updates.push('DWR_APP_BY = ?');
      params.push(req.user?.USERNAME || 'admin');
      updates.push('DWR_APP_DATE = NOW()');
    } else if (statusProvided && nextDsrStatus !== 'approved') {
      updates.push('DWR_APP_BY = NULL');
      updates.push('DWR_APP_DATE = NULL');
    }

    if (updates.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'No fields provided to update'
      });
    }

    updates.push('LAST_USER = ?');
    params.push(req.user?.USERNAME || 'admin');
    updates.push('TIME_STAMP = NOW()');
    params.push(dwrId);

    await db.promise().query(
      `UPDATE dwr_detail SET ${updates.join(', ')} WHERE DWR_ID = ?`,
      params
    );

    const [updatedRows] = await db.promise().query(
      `SELECT DWR_ID, DWR_STATUS, DWR_EXPENSES, DWR_EXPENSE_STATUS, DWR_REMARKS, DWR_ADMIN_REMARKS, DWR_APP_BY, DWR_APP_DATE
       FROM dwr_detail WHERE DWR_ID = ? LIMIT 1`,
      [dwrId]
    );

    res.json({
      success: true,
      message: 'DSR updated successfully',
      data: {
        dwr_id: updatedRows[0].DWR_ID,
        status: updatedRows[0].DWR_STATUS,
        expenses: Number(updatedRows[0].DWR_EXPENSES) || 0,
        expense_status: updatedRows[0].DWR_EXPENSE_STATUS || 'pending',
        remarks: updatedRows[0].DWR_REMARKS || '',
        admin_remarks: updatedRows[0].DWR_ADMIN_REMARKS || '',
        approved_by: updatedRows[0].DWR_APP_BY || null,
        approved_date: updatedRows[0].DWR_APP_DATE || null,
        previous_status: existing.DWR_STATUS,
      }
    });
  } catch (error) {
    console.error('Update employee DSR record error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating DSR details',
      error: error.message
    });
  }
};

const updateEmployeeDwrOrdersStatus = async (req, res) => {
  try {
    const { dwrId } = req.params;
    const { action, order_ids: orderIds } = req.body;
    const normalizedAction = String(action || '').toLowerCase();

    if (!['approve', 'reject'].includes(normalizedAction)) {
      return res.status(400).json({
        success: false,
        message: 'action must be approve or reject'
      });
    }

    const nextStatus = normalizedAction === 'approve' ? 'confirmed' : 'cancelled';

    const [dwrRows] = await db.promise().query(
      `SELECT DWR_ID, DWR_EMP_ID, DATE(DWR_DATE) as work_date
       FROM dwr_detail WHERE DWR_ID = ? AND DEL_STATUS = 0 LIMIT 1`,
      [dwrId]
    );

    if (dwrRows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'DSR record not found'
      });
    }

    const dwr = dwrRows[0];
    let targetOrderIds = Array.isArray(orderIds)
      ? orderIds.map((id) => Number(id)).filter((id) => !Number.isNaN(id))
      : [];

    if (targetOrderIds.length === 0) {
      const [linkedOrderIds] = await db.promise().query(
        `SELECT DISTINCT CDWR_CUST_ORDER_ID as ORDER_ID
         FROM cdwr_detail
         WHERE CDWR_VDWR_ID = ? AND DEL_STATUS = '0' AND CDWR_CUST_ORDER_ID IS NOT NULL`,
        [dwrId]
      );

      if (linkedOrderIds.length > 0) {
        targetOrderIds = linkedOrderIds.map((row) => Number(row.ORDER_ID));
      } else {
        const [orderRows] = await db.promise().query(
          `SELECT CO_ID as ORDER_ID
           FROM cust_order
           WHERE CREATED_BY = ? AND DATE(CREATED_DATE) = ?`,
          [String(dwr.DWR_EMP_ID), dwr.work_date]
        );
        targetOrderIds = orderRows.map((row) => Number(row.ORDER_ID));
      }
    }

    if (targetOrderIds.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'No orders found for this DSR'
      });
    }

    if (nextStatus === 'cancelled') {
      for (const orderId of targetOrderIds) {
        const [orderRows] = await db.promise().query(
          'SELECT CO_ID, CO_STATUS, CREATED_DATE FROM cust_order WHERE CO_ID = ? LIMIT 1',
          [orderId]
        );
        if (orderRows.length === 0) continue;
        const previousStatus = String(orderRows[0].CO_STATUS || '').toLowerCase();
        if (previousStatus !== 'cancelled' && previousStatus !== 'delivered') {
          await restoreProductStock(db.promise(), orderId, orderRows[0].CREATED_DATE);
        }
      }
    }

    await db.promise().query(
      `UPDATE cust_order
       SET CO_STATUS = ?, UPDATED_DATE = NOW()
       WHERE CO_ID IN (?)`,
      [nextStatus, targetOrderIds]
    );

    res.json({
      success: true,
      message: `Orders ${normalizedAction}d successfully`,
      data: {
        updated_count: targetOrderIds.length,
        order_ids: targetOrderIds,
        status: nextStatus,
      }
    });
  } catch (error) {
    console.error('Update DSR orders status error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating DSR orders',
      error: error.message
    });
  }
};

const getLowStockProducts = async (req, res) => {
  try {
    const {
      page = 1,
      limit = 10,
      type = 'all',
      category,
      subCategory,
      sortBy = 'PROD_QOH',
      sortOrder = 'ASC',
      search
    } = req.query;

    const offset = (parseInt(page, 10) - 1) * parseInt(limit, 10);
    const allowedSort = {
      PROD_QOH: 'PROD_QOH',
      PROD_NAME: 'PROD_NAME',
      PROD_REORDER_LEVEL: 'PROD_REORDER_LEVEL',
      PROD_ID: 'PROD_ID',
      PROD_SP: 'PROD_SP',
      SHORTAGE_QUANTITY: 'SHORTAGE_QUANTITY'
    };
    const sortColumn = allowedSort[sortBy] || 'PROD_QOH';
    const order = String(sortOrder).toUpperCase() === 'DESC' ? 'DESC' : 'ASC';

    let where = `WHERE (p.DEL_STATUS IS NULL OR p.DEL_STATUS != 'Y')`;
    const params = [];

    if (type === 'out_of_stock') {
      where += ' AND CAST(p.PROD_QOH AS DECIMAL(10,2)) <= 0';
    } else if (type === 'low_stock') {
      where += ' AND CAST(p.PROD_QOH AS DECIMAL(10,2)) > 0 AND CAST(p.PROD_QOH AS DECIMAL(10,2)) <= CAST(p.PROD_REORDER_LEVEL AS DECIMAL(10,2))';
    } else if (type === 'normal') {
      where += ' AND CAST(p.PROD_QOH AS DECIMAL(10,2)) > CAST(p.PROD_REORDER_LEVEL AS DECIMAL(10,2))';
    } else if (type !== 'all') {
      where += ' AND CAST(p.PROD_QOH AS DECIMAL(10,2)) <= CAST(p.PROD_REORDER_LEVEL AS DECIMAL(10,2))';
    }

    if (category) {
      where += ' AND p.PROD_CAT_ID = ?';
      params.push(category);
    }
    if (subCategory) {
      where += ' AND p.PROD_SUB_CAT_ID = ?';
      params.push(subCategory);
    }
    if (search) {
      where += ' AND (p.PROD_NAME LIKE ? OR p.PROD_CODE LIKE ?)';
      params.push(`%${search}%`, `%${search}%`);
    }

    const [products] = await db.promise().query(
      `SELECT p.*, c.CATEGORY_NAME, sc.SUB_CATEGORY_NAME,
              CASE
                WHEN CAST(p.PROD_QOH AS DECIMAL(10,2)) <= 0 THEN 'OUT_OF_STOCK'
                WHEN CAST(p.PROD_QOH AS DECIMAL(10,2)) <= CAST(p.PROD_REORDER_LEVEL AS DECIMAL(10,2)) THEN 'LOW_STOCK'
                ELSE 'NORMAL'
              END as STOCK_STATUS,
              GREATEST(CAST(p.PROD_REORDER_LEVEL AS DECIMAL(10,2)) - CAST(p.PROD_QOH AS DECIMAL(10,2)), 0) as SHORTAGE_QUANTITY
       FROM product_master p
       LEFT JOIN category c ON p.PROD_CAT_ID = c.CATEGORY_ID
       LEFT JOIN sub_category sc ON p.PROD_SUB_CAT_ID = sc.SUB_CATEGORY_ID
       ${where}
       ORDER BY ${sortColumn} ${order}
       LIMIT ? OFFSET ?`,
      [...params, parseInt(limit, 10), offset]
    );

    const [countResult] = await db.promise().query(
      `SELECT COUNT(*) as total FROM product_master p ${where}`,
      params
    );

    const [stats] = await db.promise().query(`
      SELECT
        SUM(CASE WHEN CAST(PROD_QOH AS DECIMAL(10,2)) <= 0 THEN 1 ELSE 0 END) as outOfStockCount,
        SUM(CASE WHEN CAST(PROD_QOH AS DECIMAL(10,2)) > 0 AND CAST(PROD_QOH AS DECIMAL(10,2)) <= CAST(PROD_REORDER_LEVEL AS DECIMAL(10,2)) THEN 1 ELSE 0 END) as lowStockCount,
        SUM(CASE WHEN CAST(PROD_QOH AS DECIMAL(10,2)) <= CAST(PROD_REORDER_LEVEL AS DECIMAL(10,2)) THEN 1 ELSE 0 END) as totalLowStockProducts
      FROM product_master
      WHERE DEL_STATUS IS NULL OR DEL_STATUS != 'Y'
    `);

    const [availableCategories] = await db.promise().query(
      `SELECT CATEGORY_ID as CAT_ID, CATEGORY_NAME as CAT_NAME
       FROM category
       WHERE DEL_STATUS IS NULL OR DEL_STATUS != 'Y'
       ORDER BY CATEGORY_NAME`
    );

    const total = countResult[0].total;
    const currentPage = parseInt(page, 10);
    const pageLimit = parseInt(limit, 10);
    const totalPages = Math.ceil(total / pageLimit) || 1;

    res.json({
      success: true,
      data: {
        products,
        statistics: {
          outOfStockCount: stats[0].outOfStockCount || 0,
          lowStockCount: stats[0].lowStockCount || 0,
          totalLowStockProducts: stats[0].totalLowStockProducts || 0
        },
        pagination: {
          currentPage,
          totalPages,
          totalProducts: total,
          limit: pageLimit,
          hasNext: currentPage < totalPages,
          hasPrev: currentPage > 1
        },
        filters: {
          type,
          category: category || null,
          subCategory: subCategory || null,
          search: search || null,
          availableCategories
        }
      }
    });
  } catch (error) {
    console.error('Low stock products error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching low stock products',
      error: error.message
    });
  }
};

const updateProductStock = async (req, res) => {
  try {
    const { productId } = req.params;
    const { PROD_QOH, PROD_REORDER_LEVEL } = req.body;

    if (PROD_QOH === undefined && PROD_REORDER_LEVEL === undefined) {
      return res.status(400).json({
        success: false,
        message: 'At least one field (PROD_QOH or PROD_REORDER_LEVEL) is required'
      });
    }

    const [existing] = await db.promise().query(
      'SELECT PROD_ID FROM product_master WHERE PROD_ID = ?',
      [productId]
    );
    if (existing.length === 0) {
      return res.status(404).json({ success: false, message: 'Product not found' });
    }

    const fields = [];
    const values = [];
    if (PROD_QOH !== undefined) {
      fields.push('PROD_QOH = ?');
      values.push(PROD_QOH);
    }
    if (PROD_REORDER_LEVEL !== undefined) {
      fields.push('PROD_REORDER_LEVEL = ?');
      values.push(PROD_REORDER_LEVEL);
    }
    fields.push('UPDATED_BY = ?', 'UPDATED_DATE = NOW()');
    values.push(req.user.USERNAME, productId);

    await db.promise().query(
      `UPDATE product_master SET ${fields.join(', ')} WHERE PROD_ID = ?`,
      values
    );

    const [updated] = await db.promise().query(
      'SELECT * FROM product_master WHERE PROD_ID = ?',
      [productId]
    );

    res.json({
      success: true,
      message: 'Product stock updated successfully',
      data: updated[0]
    });
  } catch (error) {
    console.error('Update product stock error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating product stock',
      error: error.message
    });
  }
};

const promoteEmployeeToAdmin = async (req, res) => {
  try {
    const { userId } = req.params;
    const [users] = await db.promise().query(
      `SELECT USER_ID, UL_ID, USERNAME, EMAIL, MOBILE, CITY, PROVINCE, ZIP, ADDRESS, PHOTO, FCM_TOKEN,
              CREATED_DATE, CREATED_BY, UPDATED_DATE, UPDATED_BY, USER_TYPE, ISACTIVE, is_otp_verify
       FROM user_info WHERE USER_ID = ? AND USER_TYPE = 'employee'`,
      [userId]
    );

    if (users.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Employee not found'
      });
    }

    await db.promise().query(
      `UPDATE user_info SET USER_TYPE = 'admin', UL_ID = 1, UPDATED_BY = ?, UPDATED_DATE = NOW() WHERE USER_ID = ?`,
      [req.user.USERNAME, userId]
    );

    const [updated] = await db.promise().query(
      `SELECT USER_ID, UL_ID, USERNAME, EMAIL, MOBILE, CITY, PROVINCE, ZIP, ADDRESS, PHOTO, FCM_TOKEN,
              CREATED_DATE, CREATED_BY, UPDATED_DATE, UPDATED_BY, USER_TYPE, ISACTIVE, is_otp_verify
       FROM user_info WHERE USER_ID = ?`,
      [userId]
    );

    res.json({
      success: true,
      message: 'Employee promoted to admin successfully',
      data: {
        user: updated[0],
        promotion_details: {
          previous_role: 'employee',
          new_role: 'admin',
          previous_user_level: users[0].UL_ID || 0,
          new_user_level: 1,
          promoted_by: req.user.USERNAME,
          promotion_date: new Date().toISOString()
        }
      }
    });
  } catch (error) {
    console.error('Promote employee error:', error);
    res.status(500).json({
      success: false,
      message: 'Error promoting employee to admin',
      error: error.message
    });
  }
};

const buildCustomerRetailerQuery = (query, searchOnly = false) => {
  const {
    page = 1,
    limit = 10,
    userType = 'customer',
    isActive,
    city,
    state,
    country,
    retStatus,
    search
  } = query;

  const where = ["u.USER_TYPE = ?"];
  const params = [userType];

  if (isActive) {
    where.push('u.ISACTIVE = ?');
    params.push(isActive);
  }
  if (city) {
    where.push('u.CITY = ?');
    params.push(city);
  }
  if (state) {
    where.push('u.PROVINCE = ?');
    params.push(state);
  }
  if (country) {
    where.push('(r.RET_COUNTRY = ? OR r.RET_COUNTRY IS NULL)');
    params.push(country);
  }
  if (retStatus) {
    where.push('r.RET_DEL_STATUS = ?');
    params.push(retStatus);
  }
  if (search) {
    where.push('(u.USERNAME LIKE ? OR u.EMAIL LIKE ? OR u.MOBILE LIKE ? OR u.CITY LIKE ? OR r.RET_SHOP_NAME LIKE ?)');
    const like = `%${search}%`;
    params.push(like, like, like, like, like);
  }
  if (searchOnly && !search) {
    where.push('1 = 0');
  }

  return { page: parseInt(page, 10), limit: parseInt(limit, 10), where: where.join(' AND '), params, filters: query };
};

const fetchCustomersWithRetailer = async (req, res, searchOnly = false) => {
  try {
    const built = buildCustomerRetailerQuery(searchOnly ? { ...req.query, search: req.query.query || req.query.search } : req.query, searchOnly);
    const offset = (built.page - 1) * built.limit;

    const selectSql = `
      SELECT
        u.USER_ID, u.UL_ID, u.USERNAME, u.EMAIL, u.MOBILE,
        u.CITY as USER_CITY, u.PROVINCE as USER_PROVINCE, u.ZIP as USER_ZIP, u.ADDRESS as USER_ADDRESS,
        u.PHOTO as USER_PHOTO, u.FCM_TOKEN, u.CREATED_DATE as USER_CREATED_DATE, u.CREATED_BY as USER_CREATED_BY,
        u.UPDATED_DATE as USER_UPDATED_DATE, u.UPDATED_BY as USER_UPDATED_BY, u.USER_TYPE, u.ISACTIVE as USER_ISACTIVE, u.is_otp_verify,
        r.RET_ID, r.RET_CODE, r.RET_TYPE, r.RET_NAME, r.RET_SHOP_NAME, r.RET_MOBILE_NO, r.RET_ADDRESS, r.RET_PIN_CODE,
        r.RET_EMAIL_ID, r.RET_PHOTO, r.RET_COUNTRY, r.RET_STATE, r.RET_CITY, r.RET_GST_NO, r.RET_LAT, r.RET_LONG,
        r.RET_DEL_STATUS, r.CREATED_DATE as RET_CREATED_DATE, r.UPDATED_DATE as RET_UPDATED_DATE,
        r.CREATED_BY as RET_CREATED_BY, r.UPDATED_BY as RET_UPDATED_BY, r.SHOP_OPEN_STATUS, r.BARCODE_URL
      FROM user_info u
      LEFT JOIN retailer_info r ON u.MOBILE = r.RET_MOBILE_NO
      WHERE ${built.where}
      ORDER BY u.CREATED_DATE DESC
      LIMIT ? OFFSET ?
    `;

    const [customers] = await db.promise().query(selectSql, [...built.params, built.limit, offset]);
    const [countResult] = await db.promise().query(
      `SELECT COUNT(*) as total FROM user_info u LEFT JOIN retailer_info r ON u.MOBILE = r.RET_MOBILE_NO WHERE ${built.where}`,
      built.params
    );

    const total = countResult[0].total;
    const totalPages = Math.ceil(total / built.limit) || 1;

    res.json({
      success: true,
      data: {
        customers,
        pagination: {
          currentPage: built.page,
          totalPages,
          totalCustomers: total,
          limit: built.limit,
          hasNext: built.page < totalPages,
          hasPrev: built.page > 1
        },
        filters: built.filters,
        searchQuery: req.query.query || req.query.search || null
      },
      accessedBy: req.user.USERNAME,
      accessedByRole: req.user.USER_TYPE
    });
  } catch (error) {
    console.error('Customers with retailer details error:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching customers with retailer details',
      error: error.message
    });
  }
};

const getCustomersWithRetailerDetails = (req, res) => fetchCustomersWithRetailer(req, res, false);
const searchCustomersWithRetailerDetails = (req, res) => fetchCustomersWithRetailer(req, res, true);

const updateStoreDetails = async (req, res) => {
  try {
    const storeName = String(req.body.storeName || req.body.app_name || '').trim();
    const storeTagline = String(req.body.storeTagline || req.body.store_tagline || '').trim();
    const deliveringTime = String(req.body.deliveringTime || req.body.delivering_time || '').trim();

    if (!storeName) {
      return res.status(400).json({
        success: false,
        message: 'Store name is required'
      });
    }
    if (!storeTagline) {
      return res.status(400).json({
        success: false,
        message: 'Store tagline is required'
      });
    }
    if (!deliveringTime) {
      return res.status(400).json({
        success: false,
        message: 'Delivering time is required'
      });
    }

    await ensureAppSettingsStoreColumns(db);

    const [existing] = await db.promise().query('SELECT id FROM app_settings LIMIT 1');
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Store settings not found'
      });
    }

    await db.promise().query(
      `UPDATE app_settings SET
        app_name = ?,
        store_tagline = ?,
        delivering_time = ?,
        updated_at = NOW()
      WHERE id = ?`,
      [storeName, storeTagline, deliveringTime, existing[0].id]
    );

    res.json({
      success: true,
      message: 'Store details updated successfully',
      data: {
        store_name: storeName,
        store_tagline: storeTagline,
        delivering_time: deliveringTime
      }
    });
  } catch (error) {
    console.error('Update store details error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating store details',
      error: error.message
    });
  }
};

const updateStoreVisibility = async (req, res) => {
  try {
    const toFlag = (value, fallback = 1) => {
      if (value === undefined || value === null || value === '') return fallback;
      if (typeof value === 'boolean') return value ? 1 : 0;
      const normalized = String(value).trim().toLowerCase();
      if (['1', 'true', 'yes', 'show', 'on'].includes(normalized)) return 1;
      if (['0', 'false', 'no', 'hide', 'off'].includes(normalized)) return 0;
      return fallback;
    };

    const payload = {
      show_store_category: toFlag(req.body.show_store_category ?? req.body.showStoreCategory),
      show_store_subcategory: toFlag(req.body.show_store_subcategory ?? req.body.showStoreSubcategory),
      show_store_brands: toFlag(req.body.show_store_brands ?? req.body.showStoreBrands),
      show_store_advertisement: toFlag(req.body.show_store_advertisement ?? req.body.showStoreAdvertisement),
      show_store_details: toFlag(req.body.show_store_details ?? req.body.showStoreDetails),
    };

    await ensureAppSettingsStoreColumns(db);

    const [existing] = await db.promise().query('SELECT id FROM app_settings LIMIT 1');
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Store settings not found'
      });
    }

    await db.promise().query(
      `UPDATE app_settings SET
        show_store_category = ?,
        show_store_subcategory = ?,
        show_store_brands = ?,
        show_store_advertisement = ?,
        show_store_details = ?,
        updated_at = NOW()
      WHERE id = ?`,
      [
        payload.show_store_category,
        payload.show_store_subcategory,
        payload.show_store_brands,
        payload.show_store_advertisement,
        payload.show_store_details,
        existing[0].id
      ]
    );

    res.json({
      success: true,
      message: 'Store visibility updated successfully',
      data: {
        show_store_category: payload.show_store_category === 1,
        show_store_subcategory: payload.show_store_subcategory === 1,
        show_store_brands: payload.show_store_brands === 1,
        show_store_advertisement: payload.show_store_advertisement === 1,
        show_store_details: payload.show_store_details === 1,
      }
    });
  } catch (error) {
    console.error('Update store visibility error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating store visibility',
      error: error.message
    });
  }
};

const addAdvertisement = async (req, res) => {
  try {
    const imageUrl = req.uploadedFile?.filename || String(req.body.image_url || req.body.adImage || '').trim() || null;
    const isShow = toShowFlag(req.body.isShow ?? req.body.is_show, 1);
    if (!imageUrl) {
      return res.status(400).json({
        success: false,
        message: 'Advertisement image is required'
      });
    }

    const [result] = await db.promise().query(
      'INSERT INTO advertising (image_url, is_show, created_at) VALUES (?, ?, NOW())',
      [imageUrl, isShow]
    );

    res.status(201).json({
      success: true,
      message: 'Advertisement added successfully',
      advertisementId: result.insertId,
      data: {
        id: result.insertId,
        image_url: imageUrl,
        is_show: isShow
      }
    });
  } catch (error) {
    console.error('Add advertisement error:', error);
    res.status(500).json({
      success: false,
      message: 'Error adding advertisement',
      error: error.message
    });
  }
};

const editAdvertisement = async (req, res) => {
  try {
    const { advertisementId } = req.params;
    const isShow = toShowFlag(req.body.isShow ?? req.body.is_show, 1);
    const [existing] = await db.promise().query(
      'SELECT id, image_url FROM advertising WHERE id = ?',
      [advertisementId]
    );

    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Advertisement not found'
      });
    }

    const imageUrl = req.uploadedFile?.filename || String(req.body.image_url || req.body.adImage || '').trim() || existing[0].image_url;

    await db.promise().query(
      'UPDATE advertising SET image_url = ?, is_show = ? WHERE id = ?',
      [imageUrl, isShow, advertisementId]
    );

    res.json({
      success: true,
      message: 'Advertisement updated successfully',
      data: {
        id: Number(advertisementId),
        image_url: imageUrl,
        is_show: isShow
      }
    });
  } catch (error) {
    console.error('Edit advertisement error:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating advertisement',
      error: error.message
    });
  }
};

module.exports = {
  addProduct,
  editProduct,
  addCategory,
  editCategory,
  addSubCategory,
  editSubCategory,
  addBrand,
  editBrand,
  updateStoreDetails,
  updateStoreVisibility,
  addAdvertisement,
  editAdvertisement,
  fetchUsers,
  searchUsers,
  editUser,
  fetchAllOrders,
  editOrderStatus,
  getAllRetailers,
  addRetailer,
  editRetailer,
  getSingleRetailer,
  resetRetailerPassword,
  getOrderDetails,
  searchOrders,
  fetchEmployees,
  fetchEmployeeOrders,
  getRetailerByPhone,
  createCustomer,
  createCustomerWithMultipleAddresses,
  getCustomerDetails,
  searchCustomers,
  createEmployeeUser,
  createAdminUser,
  getUserDetails,
  searchAdminEmployeeUsers,
  updateUserStatus,
  getEmployeeDwrDetails,
  getEmployeeDwrRecord,
  updateEmployeeDwrRecord,
  updateEmployeeDwrOrdersStatus,
  getLowStockProducts,
  updateProductStock,
  promoteEmployeeToAdmin,
  getCustomersWithRetailerDetails,
  searchCustomersWithRetailerDetails
}; 