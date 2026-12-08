const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth.middleware');
const { createOrder } = require('../controllers/payment.controller');

router.post('/create-order', authMiddleware, createOrder);

module.exports = router;
