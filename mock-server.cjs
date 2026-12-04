const http = require('http');

const products = [
  { $id: '1', name: 'Sample Item', description: 'A test product', price: 100, paymentMethod: 'gcash', gcashNumber: '09171234567', gcashName: 'Juan Dela Cruz' },
  { $id: '2', name: 'Cash Item', description: 'Cash only', price: 50, paymentMethod: 'cash' }
];

const server = http.createServer((req, res) => {
  res.setHeader('Content-Type', 'application/json');
  res.setHeader('Access-Control-Allow-Origin', '*');
  if (req.url === '/products' || req.url.startsWith('/products?')) {
    res.writeHead(200);
    res.end(JSON.stringify({ products }));
  } else if (req.url.startsWith('/products/')) {
    const id = req.url.split('/').pop();
    const product = products.find(p => p.$id === id) || products[0];
    res.writeHead(200);
    res.end(JSON.stringify(product));
  } else if (req.url.startsWith('/orders/')) {
    const id = req.url.split('/').pop();
    res.writeHead(200);
    res.end(JSON.stringify({ clientSecret: 'gcash_ref_' + Date.now() }));
  } else {
    res.writeHead(404);
    res.end(JSON.stringify({ error: 'Not found' }));
  }
});

server.listen(9090, () => {
  console.log('Mock server running on http://localhost:9090');
});
