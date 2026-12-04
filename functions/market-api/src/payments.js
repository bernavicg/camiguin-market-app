'use strict';

const stripe = require('stripe')(process.env.STRIPE_SECRET_KEY || 'sk_test_default');

/**
 * Create a Stripe PaymentIntent for an order.
 *
 * Expected request body (JSON):
 * {
 *   "amount": 1999,           // amount in smallest currency unit (cents)
 *   "currency": "usd",        // ISO 4217 currency code
 *   "receipt_email": "user@example.com",
 *   "order_id": "order_12345"
 * }
 *
 * Returns JSON:
 * {
 *   "clientSecret": "...",
 *   "paymentIntentId": "...",
 *   "orderId": "order_12345"
 * }
 */
exports.createPaymentIntent = async function (req) {
  const { amount, currency, receipt_email, order_id } = req.body || {};

  if (!amount || !currency) {
    return {
      statusCode: 400,
      body: JSON.stringify({ error: 'amount and currency are required' }),
    };
  }

  const paymentIntent = await stripe.paymentIntents.create({
    amount,
    currency,
    receipt_email,
    metadata: { order_id },
    // idempotency key can be derived from order_id if desired
  });

  return {
    statusCode: 200,
    body: JSON.stringify({
      clientSecret: paymentIntent.client_secret,
      paymentIntentId: paymentIntent.id,
      orderId: order_id,
    }),
  };
};

/**
 * Route handler for POST /.netlify/functions/market-api/payments
 * (or whatever entrypoint your serverless framework uses).
 */
exports.handler = async function (event) {
  if (event.httpMethod !== 'POST') {
    return {
      statusCode: 405,
      body: JSON.stringify({ error: 'Method not allowed' }),
    };
  }

  try {
    const result = await exports.createPaymentIntent({ body: JSON.parse(event.body) });
    return {
      statusCode: result.statusCode,
      headers: { 'Content-Type': 'application/json' },
      body: result.body,
    };
  } catch (err) {
    console.error('Stripe payment error:', err);
    return {
      statusCode: 500,
      body: JSON.stringify({ error: err.message || 'Internal server error' }),
    };
  }
};
