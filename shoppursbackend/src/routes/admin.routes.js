const express = require('express');
const router = express.Router();
const adminMiddleware = require('../middleware/admin.middleware');
const {
  productImagesUpload,
  retailerProfileUpload,
  userProfileUpload,
  categoryImageUpload,
  subCategoryImageUpload,
  brandImageUpload,
  advertisingImageUpload
} = require('../middleware/upload.middleware');
const {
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
} = require('../controllers/admin.controller');
const { getCustomerLeads, searchCustomerLeads } = require('../controllers/customerLead.controller');

// Apply admin middleware to all routes
router.use(adminMiddleware);

// Product Management Routes
router.post('/add-product', productImagesUpload, addProduct);
router.put('/edit-product/:productId', productImagesUpload, editProduct);

// Category Management Routes
router.post('/add-category', categoryImageUpload, addCategory);
router.put('/edit-category/:categoryId', categoryImageUpload, editCategory);
router.post('/add-subcategory', subCategoryImageUpload, addSubCategory);
router.put('/edit-subcategory/:subCategoryId', subCategoryImageUpload, editSubCategory);
router.post('/add-brand', brandImageUpload, addBrand);
router.put('/edit-brand/:brandId', brandImageUpload, editBrand);
router.put('/store-details', updateStoreDetails);
router.put('/store-visibility', updateStoreVisibility);
router.post('/add-advertisement', advertisingImageUpload, addAdvertisement);
router.put('/edit-advertisement/:advertisementId', advertisingImageUpload, editAdvertisement);

// User Management Routes
router.get('/fetch-user', fetchUsers);
router.get('/search-user', searchUsers);
router.put('/edit-user/:userId', userProfileUpload, editUser);

// Order Management Routes
router.get('/fetch-all-orders', fetchAllOrders);
router.get('/get-order-details/:orderId', getOrderDetails);
router.put('/edit-order-status/:orderId', editOrderStatus);
router.get('/search-orders', searchOrders);

// Retailer Management Routes
router.get('/get-all-retailer-list', getAllRetailers);
router.post('/add-retailer', addRetailer);
router.put('/edit-retailer/:retailerId', retailerProfileUpload, editRetailer);
router.put('/reset-retailer-password/:retailerId', resetRetailerPassword);
router.get('/get-details-single-retailer/:retailerId', getSingleRetailer);
router.get('/get-retailer-by-phone/:phone', getRetailerByPhone);

// Employee Management Routes
router.get('/employees', fetchEmployees);
router.get('/employee-orders/:employeeId', fetchEmployeeOrders);
router.get('/employee-dwr-details/:userId', getEmployeeDwrDetails);
router.get('/employee-dwr-record/:dwrId', getEmployeeDwrRecord);
router.put('/employee-dwr-record/:dwrId', updateEmployeeDwrRecord);
router.put('/employee-dwr-record/:dwrId/orders-status', updateEmployeeDwrOrdersStatus);

// Customer Management Routes
router.post('/create-customer', createCustomer);
router.post('/create-customer-with-addresses', createCustomerWithMultipleAddresses);
router.get('/get-customer-details/:customerId', getCustomerDetails);
router.get('/search-customers', searchCustomers);

// User Management Routes (Employee & Admin Creation)
router.post('/create-employee-user', createEmployeeUser);
router.post('/create-admin-user', createAdminUser);
router.get('/get-user-details/:userId', getUserDetails);
router.get('/search-admin-employee-users', searchAdminEmployeeUsers);
router.put('/update-user-status/:userId', updateUserStatus);
router.put('/promote-employee-to-admin/:userId', promoteEmployeeToAdmin);

// Stock and reporting routes used by the admin app
router.get('/low-stock-products', getLowStockProducts);
router.put('/update-product-stock/:productId', updateProductStock);
router.get('/customers-with-retailer-details', getCustomersWithRetailerDetails);
router.get('/search-customers-with-retailer-details', searchCustomersWithRetailerDetails);
router.get('/customer-leads', getCustomerLeads);
router.get('/search-customer-leads', searchCustomerLeads);

module.exports = router; 