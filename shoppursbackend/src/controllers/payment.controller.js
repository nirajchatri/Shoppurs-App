const axios = require('axios');

// Public key used by the app historically when .env is not configured.
const FALLBACK_RAZORPAY_KEY_ID = 'rzp_live_X3RmU39D7glHmZ';

const createOrder = async (req, res) => {
  try {
    const { amount, currency = 'INR', receipt } = req.body;
    const parsedAmount = parseInt(amount, 10);

    if (!parsedAmount || parsedAmount <= 0) {
      return res.status(400).json({
        success: false,
        message: 'A valid amount in paise is required'
      });
    }

    const keyId = process.env.RAZORPAY_KEY_ID || FALLBACK_RAZORPAY_KEY_ID;
    const keySecret = process.env.RAZORPAY_KEY_SECRET;
    const receiptId = String(receipt || `receipt_${Date.now()}`).slice(0, 40);

    // Preferred path: create a real Razorpay order when secret is configured
    if (keyId && keySecret) {
      try {
        const razorpayResponse = await axios.post(
          'https://api.razorpay.com/v1/orders',
          {
            amount: parsedAmount,
            currency,
            receipt: receiptId
          },
          {
            auth: {
              username: keyId,
              password: keySecret
            },
            timeout: 15000
          }
        );

        return res.json({
          success: true,
          message: 'Payment order created',
          data: {
            orderId: razorpayResponse.data.id,
            amount: razorpayResponse.data.amount,
            currency: razorpayResponse.data.currency,
            receipt: razorpayResponse.data.receipt,
            key: keyId
          }
        });
      } catch (apiError) {
        console.error(
          'Create payment order error:',
          apiError.response?.data || apiError.message
        );
        return res.status(502).json({
          success: false,
          message: 'Error creating payment order with Razorpay',
          error:
            apiError.response?.data?.error?.description ||
            apiError.message
        });
      }
    }

    // Fallback: allow checkout with public key only (no server order id).
    // Useful for local/dev when RAZORPAY_KEY_SECRET is not set.
    console.warn(
      'RAZORPAY_KEY_SECRET missing — returning client checkout payload without Razorpay order_id'
    );

    return res.json({
      success: true,
      message: 'Payment checkout ready',
      data: {
        orderId: null,
        amount: parsedAmount,
        currency,
        receipt: receiptId,
        key: keyId
      }
    });
  } catch (error) {
    console.error('Create payment order error:', error.message);
    res.status(500).json({
      success: false,
      message: 'Error creating payment order',
      error: error.message
    });
  }
};

module.exports = { createOrder };
