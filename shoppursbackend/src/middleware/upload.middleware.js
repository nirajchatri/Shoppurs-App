const multer = require('multer');
const path = require('path');
const fs = require('fs');

// Ensure upload directories exist
const createDirectory = (dirPath) => {
  if (!fs.existsSync(dirPath)) {
    fs.mkdirSync(dirPath, { recursive: true });
  }
};

// Create upload directories
const uploadsRoot = path.resolve(__dirname, '../../uploads');
createDirectory(path.join(uploadsRoot, 'retailers/profiles'));
createDirectory(path.join(uploadsRoot, 'retailers/barcodes'));
createDirectory(path.join(uploadsRoot, 'products'));
createDirectory(path.join(uploadsRoot, 'orders'));
createDirectory(path.join(uploadsRoot, 'users/profiles'));
createDirectory(path.join(uploadsRoot, 'category'));
createDirectory(path.join(uploadsRoot, 'subcategory'));
createDirectory(path.join(uploadsRoot, 'brands'));
createDirectory(path.join(uploadsRoot, 'advertising'));

// File filter function for images
const imageFilter = (req, file, cb) => {
  // Check if file is an image
  if (file.mimetype.startsWith('image/')) {
    cb(null, true);
  } else {
    cb(new Error('Only image files are allowed!'), false);
  }
};

// Storage configuration for retailer profile images
const retailerProfileStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, path.join(uploadsRoot, 'retailers/profiles'));
  },
  filename: (req, file, cb) => {
    // Generate unique filename: retailer_profile_timestamp_originalname
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    const extension = path.extname(file.originalname);
    cb(null, `retailer_profile_${uniqueSuffix}${extension}`);
  }
});

// Storage configuration for retailer barcode images
const retailerBarcodeStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, path.join(uploadsRoot, 'retailers/barcodes'));
  },
  filename: (req, file, cb) => {
    // Generate unique filename: retailer_barcode_timestamp_originalname
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    const extension = path.extname(file.originalname);
    cb(null, `retailer_barcode_${uniqueSuffix}${extension}`);
  }
});

// Storage configuration for product images
const productImageStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, path.join(uploadsRoot, 'products'));
  },
  filename: (req, file, cb) => {
    // Generate unique filename: product_timestamp_originalname
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    const extension = path.extname(file.originalname);
    cb(null, `product_${uniqueSuffix}${extension}`);
  }
});

// Storage configuration for order payment images
const orderPaymentStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, path.join(uploadsRoot, 'orders'));
  },
  filename: (req, file, cb) => {
    // Generate unique filename: payment_timestamp_originalname
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    const extension = path.extname(file.originalname);
    cb(null, `payment_${uniqueSuffix}${extension}`);
  }
});

// Storage configuration for user profile images
const userProfileStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, path.join(uploadsRoot, 'users/profiles'));
  },
  filename: (req, file, cb) => {
    // Generate unique filename: user_profile_timestamp_originalname
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    const extension = path.extname(file.originalname);
    cb(null, `user_profile_${uniqueSuffix}${extension}`);
  }
});

// Multer upload configurations
const uploadRetailerProfile = multer({
  storage: retailerProfileStorage,
  fileFilter: imageFilter,
  limits: {
    fileSize: 5 * 1024 * 1024, // 5MB limit
    files: 2 // Shop photo + owner photo
  }
}).fields([
  { name: 'profileImage', maxCount: 1 }, // Shop photo (RET_PHOTO)
  { name: 'ownerPhoto', maxCount: 1 }, // Retail owner photo (RET_OWNER_PHOTO)
]);

const uploadRetailerBarcode = multer({
  storage: retailerBarcodeStorage,
  fileFilter: imageFilter,
  limits: {
    fileSize: 5 * 1024 * 1024, // 5MB limit
    files: 1 // Only one barcode image
  }
}).single('barcodeImage'); // Field name: barcodeImage

const uploadProductImages = multer({
  storage: productImageStorage,
  fileFilter: imageFilter,
  limits: {
    fileSize: 5 * 1024 * 1024, // 5MB limit per file
    files: 3 // Maximum 3 product images
  }
}).fields([
  { name: 'prodImage1', maxCount: 1 },
  { name: 'prodImage2', maxCount: 1 },
  { name: 'prodImage3', maxCount: 1 }
]);

const uploadOrderPayment = multer({
  storage: orderPaymentStorage,
  fileFilter: imageFilter,
  limits: {
    fileSize: 5 * 1024 * 1024, // 5MB limit
    files: 1 // Only one payment image
  }
}).single('paymentImage'); // Field name: paymentImage

const uploadUserProfile = multer({
  storage: userProfileStorage,
  fileFilter: imageFilter,
  limits: {
    fileSize: 5 * 1024 * 1024, // 5MB limit
    files: 1 // Only one profile image
  }
}).single('profilePhoto'); // Field name: profilePhoto

const categoryImageStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, path.join(uploadsRoot, 'category'));
  },
  filename: (req, file, cb) => {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    const extension = path.extname(file.originalname);
    cb(null, `category_${uniqueSuffix}${extension}`);
  }
});

const subCategoryImageStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, path.join(uploadsRoot, 'subcategory'));
  },
  filename: (req, file, cb) => {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    const extension = path.extname(file.originalname);
    cb(null, `subcategory_${uniqueSuffix}${extension}`);
  }
});

const brandImageStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, path.join(uploadsRoot, 'brands'));
  },
  filename: (req, file, cb) => {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    const extension = path.extname(file.originalname);
    cb(null, `brand_${uniqueSuffix}${extension}`);
  }
});

const uploadCategoryImage = multer({
  storage: categoryImageStorage,
  fileFilter: imageFilter,
  limits: {
    fileSize: 5 * 1024 * 1024,
    files: 1
  }
}).single('catImage');

const uploadSubCategoryImage = multer({
  storage: subCategoryImageStorage,
  fileFilter: imageFilter,
  limits: {
    fileSize: 5 * 1024 * 1024,
    files: 1
  }
}).single('subCatImage');

const uploadBrandImage = multer({
  storage: brandImageStorage,
  fileFilter: imageFilter,
  limits: {
    fileSize: 5 * 1024 * 1024,
    files: 1
  }
}).single('brandImage');

const wrapSingleImageUpload = (uploader, label) => (req, res, next) => {
  uploader(req, res, (err) => {
    if (err instanceof multer.MulterError) {
      if (err.code === 'LIMIT_FILE_SIZE') {
        return res.status(400).json({
          success: false,
          message: 'File size too large. Maximum size is 5MB.'
        });
      }
      if (err.code === 'LIMIT_FILE_COUNT') {
        return res.status(400).json({
          success: false,
          message: `Too many files. Only one ${label} is allowed.`
        });
      }
      return res.status(400).json({
        success: false,
        message: 'File upload error: ' + err.message
      });
    } else if (err) {
      return res.status(400).json({
        success: false,
        message: err.message
      });
    }

    if (req.file) {
      req.uploadedFile = {
        path: req.file.path,
        filename: req.file.filename,
        originalname: req.file.originalname,
        size: req.file.size
      };
    }

    next();
  });
};

// Middleware wrapper functions with error handling
const retailerProfileUpload = (req, res, next) => {
  uploadRetailerProfile(req, res, (err) => {
    if (err instanceof multer.MulterError) {
      if (err.code === 'LIMIT_FILE_SIZE') {
        return res.status(400).json({
          success: false,
          message: 'File size too large. Maximum size is 5MB.'
        });
      }
      if (err.code === 'LIMIT_FILE_COUNT') {
        return res.status(400).json({
          success: false,
          message: 'Too many files. Maximum two images are allowed.'
        });
      }
      return res.status(400).json({
        success: false,
        message: 'File upload error: ' + err.message
      });
    } else if (err) {
      return res.status(400).json({
        success: false,
        message: err.message
      });
    }

    const toUploaded = (file) => ({
      path: file.path,
      filename: file.filename,
      originalname: file.originalname,
      size: file.size,
    });

    // Shop photo (legacy field name profileImage)
    if (req.files?.profileImage?.[0]) {
      req.uploadedFile = toUploaded(req.files.profileImage[0]);
    } else if (req.file) {
      req.uploadedFile = toUploaded(req.file);
    }

    // Retail owner photo
    if (req.files?.ownerPhoto?.[0]) {
      req.uploadedOwnerFile = toUploaded(req.files.ownerPhoto[0]);
    }
    
    next();
  });
};

const retailerBarcodeUpload = (req, res, next) => {
  uploadRetailerBarcode(req, res, (err) => {
    if (err instanceof multer.MulterError) {
      if (err.code === 'LIMIT_FILE_SIZE') {
        return res.status(400).json({
          success: false,
          message: 'File size too large. Maximum size is 5MB.'
        });
      }
      if (err.code === 'LIMIT_FILE_COUNT') {
        return res.status(400).json({
          success: false,
          message: 'Too many files. Only one barcode image is allowed.'
        });
      }
      return res.status(400).json({
        success: false,
        message: 'File upload error: ' + err.message
      });
    } else if (err) {
      return res.status(400).json({
        success: false,
        message: err.message
      });
    }
    
    // Add file path to request object for database storage
    if (req.file) {
      req.uploadedFile = {
        path: req.file.path,
        filename: req.file.filename,
        originalname: req.file.originalname,
        size: req.file.size
      };
    }
    
    next();
  });
};

const productImagesUpload = (req, res, next) => {
  uploadProductImages(req, res, (err) => {
    if (err instanceof multer.MulterError) {
      if (err.code === 'LIMIT_FILE_SIZE') {
        return res.status(400).json({
          success: false,
          message: 'File size too large. Maximum size is 5MB per image.'
        });
      }
      if (err.code === 'LIMIT_FILE_COUNT') {
        return res.status(400).json({
          success: false,
          message: 'Too many files. Maximum 3 product images are allowed.'
        });
      }
      return res.status(400).json({
        success: false,
        message: 'File upload error: ' + err.message
      });
    } else if (err) {
      return res.status(400).json({
        success: false,
        message: err.message
      });
    }
    
    // Add file paths to request object for database storage
    if (req.files) {
      req.uploadedFiles = {
        prodImage1: req.files.prodImage1 ? req.files.prodImage1[0].filename : null,
        prodImage2: req.files.prodImage2 ? req.files.prodImage2[0].filename : null,
        prodImage3: req.files.prodImage3 ? req.files.prodImage3[0].filename : null
      };
    }
    
    next();
  });
};

const orderPaymentUpload = (req, res, next) => {
  uploadOrderPayment(req, res, (err) => {
    if (err instanceof multer.MulterError) {
      if (err.code === 'LIMIT_FILE_SIZE') {
        return res.status(400).json({
          success: false,
          message: 'File size too large. Maximum size is 5MB.'
        });
      }
      if (err.code === 'LIMIT_FILE_COUNT') {
        return res.status(400).json({
          success: false,
          message: 'Too many files. Only one payment image is allowed.'
        });
      }
      return res.status(400).json({
        success: false,
        message: 'File upload error: ' + err.message
      });
    } else if (err) {
      return res.status(400).json({
        success: false,
        message: err.message
      });
    }
    
    // Add file path to request object for database storage
    if (req.file) {
      req.uploadedFile = {
        path: req.file.path,
        filename: req.file.filename,
        originalname: req.file.originalname,
        size: req.file.size
      };
    }
    
    next();
  });
};

const userProfileUpload = (req, res, next) => {
  uploadUserProfile(req, res, (err) => {
    if (err instanceof multer.MulterError) {
      if (err.code === 'LIMIT_FILE_SIZE') {
        return res.status(400).json({
          success: false,
          message: 'File size too large. Maximum size is 5MB.'
        });
      }
      if (err.code === 'LIMIT_FILE_COUNT') {
        return res.status(400).json({
          success: false,
          message: 'Too many files. Only one profile photo is allowed.'
        });
      }
      return res.status(400).json({
        success: false,
        message: 'File upload error: ' + err.message
      });
    } else if (err) {
      return res.status(400).json({
        success: false,
        message: err.message
      });
    }
    
    // Add file path to request object for database storage
    if (req.file) {
      req.uploadedFile = {
        path: req.file.path,
        filename: req.file.filename,
        originalname: req.file.originalname,
        size: req.file.size
      };
    }
    
    next();
  });
};

const advertisingImageStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, path.join(uploadsRoot, 'advertising'));
  },
  filename: (req, file, cb) => {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    const extension = path.extname(file.originalname);
    cb(null, `advertising_${uniqueSuffix}${extension}`);
  }
});

const uploadAdvertisingImage = multer({
  storage: advertisingImageStorage,
  fileFilter: imageFilter,
  limits: {
    fileSize: 5 * 1024 * 1024,
    files: 1
  }
}).single('adImage');

const categoryImageUpload = wrapSingleImageUpload(uploadCategoryImage, 'category image');
const subCategoryImageUpload = wrapSingleImageUpload(uploadSubCategoryImage, 'subcategory image');
const brandImageUpload = wrapSingleImageUpload(uploadBrandImage, 'brand image');
const advertisingImageUpload = wrapSingleImageUpload(uploadAdvertisingImage, 'advertisement image');

module.exports = {
  retailerProfileUpload,
  retailerBarcodeUpload,
  productImagesUpload,
  orderPaymentUpload,
  userProfileUpload,
  categoryImageUpload,
  subCategoryImageUpload,
  brandImageUpload,
  advertisingImageUpload
}; 