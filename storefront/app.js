/**
 * Minimal read‑only storefront for Camiguin Market.
 * Fetches product data from the deployed `market-api24` function
 * and renders a catalog grid.
 *
 * TODO: replace `API_BASE` with the real function endpoint and,
 * if required, add auth headers (e.g. Appwrite JWT).
 */
const API_BASE = new URL(
  import.meta.env.VITE_API_BASE || 'https://6b1251840026529d315c.appwrite.network/functions/market-api24'
);

/**
 * Fetch the list of products. The function should expose a GET route
 * that returns JSON; currently we call the function root and expect
 * it to return `{ products: [...] }` (or adjust the path/query as needed).
 */
async function loadProducts() {
  const sectionLoading = document.getElementById('loading');
  const sectionError = document.getElementById('error');
  const sectionProducts = document.getElementById('products');
  const productList = document.getElementById('product-list');

  sectionLoading.hidden = false;
  sectionError.hidden = true;
  sectionProducts.hidden = true;
  productList.innerHTML = '';

  try {
    const resp = await fetch(`${API_BASE}/products`, {
      // credentials: 'omit', // adjust if the function requires a session cookie
      // headers: { 'Authorization': `Bearer ${import.meta.env.VITE_API_TOKEN}` },
    });
    if (!resp.ok) throw new Error(`HTTP ${resp.status} ${resp.statusText}`);
    const data = await resp.json();
    const products = data.products || data.documents || [];

    sectionLoading.hidden = true;
    sectionProducts.hidden = false;

    if (products.length === 0) {
      productList.innerHTML = '<li><p>No products available.</p></li>';
      return;
    }

    productList.innerHTML = products
      .map(
        (p, i) => `
      <li data-id="${p.$id || p.id || i}">
        <h3>${escapeHtml(p.name || p.title || 'Unnamed product')}</h3>
        <p>${escapeHtml(p.description || '')}</p>
        <p class="price">${escapeHtml(p.price !== undefined ? `$${p.price}` : 'Price not set')}</p>
        <button class="view-detail" data-id="${p.$id || p.id || i}">View detail</button>
      </li>`
      )
      .join('');
  } catch (err) {
    console.error('Failed to load products:', err);
    sectionLoading.hidden = true;
    sectionError.hidden = false;
    sectionProducts.hidden = true;
    productList.innerHTML = `<li><p>Error loading products: ${err.message}</p></li>`;
  }
}

/** Simple HTML escape */
function escapeHtml(text) {
  const div = document.createElement('div');
  div.textContent = text;
  return div.innerHTML;
}

//bootstrap
document.addEventListener('DOMContentLoaded', () => {
  // initialize search filter after products are loaded
  const searchInput = document.getElementById('search-input');
  if (searchInput) {
    let allProducts = [];
    // cache the product list after first load
    const originalLoad = loadProducts;
    loadProducts = async () => {
      await originalLoad();
      allProducts = document.querySelectorAll('#product-list li');
    };
    let debounceTimeout = null;
    searchInput.addEventListener('input', (e) => {
      clearTimeout(debounceTimeout);
      debounceTimeout = setTimeout(() => {
        const term = e.target.value.toLowerCase().trim();
        if (term === '') {
          // show all products when the search is empty
          allProducts.forEach((li) => (li.hidden = false));
        } else {
          allProducts.forEach((li) => {
            const text = li.textContent.toLowerCase();
            li.hidden = !text.includes(term);
          });
        }
      }, 250);
    });
  }

  // simple hash‑based routing for product detail pages
  const hash = window.location.hash;
      if (hash.startsWith('#/product/')) {
    const productId = hash.substring('#/product/'.length);
    loadProductDetail(productId);
    // GCash reference is shown on pay‑button click; no Stripe initialisation needed
  }

  // detail‑view interactions
  const detailView = document.getElementById('detail-view');
  const backLink = detailView?.querySelector('.back-link');
  if (backLink) {
    backLink.addEventListener('click', () => {
      detailView.hidden = true;
      productList.hidden = false;
      searchInput?.removeAttribute('disabled');
    });
  }
});

/**
 * Load a single product by its Appwrite document ID (or numeric index) and display the detail view.
 */
async function loadProductDetail(productId) {
  const sectionLoading = document.getElementById('loading');
  const sectionError = document.getElementById('error');
  const sectionProducts = document.getElementById('products');
  const productList = document.getElementById('product-list');
  const detailName = document.getElementById('detail-product-name');
  const detailImage = document.getElementById('detail-product-image');
  const detailSpecs = document.querySelector('.detail-specs');

  // hide catalog, show loading state
  sectionProducts.hidden = true;
  detailView.hidden = false;
  detailName.textContent = 'Loading…';
  detailImage.src = '';
  detailSpecs.innerHTML = '';

  try {
    // Appwrite documents can be fetched with /products/:id or a custom endpoint.
    // Adjust the path as your function exposes.
    const resp = await fetch(`${API_BASE}/products/${productId}`, {
      // credentials: 'omit',
      // headers: { 'Authorization': `Bearer ${import.meta.env.VITE_API_TOKEN}` },
    });
    if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
    const p = await resp.json();

    // set name
    detailName.textContent = escapeHtml(p.name || p.title || 'Unnamed product');

    // image – if the function returns an image URL, use it; otherwise show a placeholder
    const imageUrl = p.imageUrl || p.image || p.photo || null;
    if (imageUrl) {
      detailImage.src = imageUrl;
      detailImage.alt = detailName.textContent;
    } else {
      detailImage.src = 'data:image/svg+xml;base64,PHN2ZyB3aWR0aD0iMzIiIGhlaWdodD0iNjEiIHZpZXdCb3g9IjAgMCAzMiA2MSI+PC9zdmc+';
    }

    // specs – render name/value pairs from the product object
    const specs = ['name', 'description', 'price', 'category', 'sku'];
    detailSpecs.innerHTML = specs
      .filter(key => p[key] !== undefined && p[key] !== null)
      .map(key => `
        <dt>${escapeHtml(key)}</dt>
        <dd>${escapeHtml(p[key])}</dd>`)
      .join('');

    // Pay button – will be wired to Stripe after the clientSecret is available
    const payBtn = document.createElement('button');
    payBtn.type = 'button';
    payBtn.className = 'pay-btn';
    payBtn.dataset.orderId = productId;
    payBtn.textContent = 'Pay now';
    document.getElementById('detail-view').appendChild(payBtn);
    payBtn.addEventListener('click', async () => {
      try {
        const resp = await fetch(`${API_BASE}?action=order.get&data={\"orderId\":\"${productId}\"});`;
        const order = await resp.json();
        const clientSecret = order?.clientSecret ?? order?.data?.clientSecret;
        if (clientSecret) {
          payBtn.textContent = `GCash Reference: ${clientSecret}`;
          alert('GCash reference shown above – enter this code in the GCash app.');
        }
      } catch (err) {
        console.error('Failed to fetch GCash reference:', err);
      }
    });
  } catch (err) {
    console.error('Failed to load product detail:', err);
    sectionLoading.hidden = true;
    sectionError.hidden = false;
    sectionProducts.hidden = false;
    detailView.hidden = true;
    productList.hidden = false;
    productList.innerHTML = `<li><p>Error loading product detail: ${err.message}</p></li>`;
  }
}

/**
 * Initialise Stripe payment handling for the current detail view.
 * Expects a `<button class="pay-btn">` to already exist in the detail container.
 */
async function initStripePayment() {
  const payBtn = document.querySelector('.pay-btn');
  if (!payBtn) return;
  const orderId = payBtn.dataset.orderId;
  if (!orderId) return;

  // Fetch the order to obtain the clientSecret (the order.create endpoint now returns it)
  try {
    const resp = await fetch(`${API_BASE}?action=order.get&data={\"orderId\":\"${orderId}\"}`, {
      method: 'GET',
      // credentials: 'omit',
      // headers: { 'Authorization': `Bearer ${import.meta.env.VITE_API_TOKEN}` },
    });
    if (!resp.ok) throw new Error('Failed to fetch order');
    const order = await resp.json();
    const clientSecret = order?.clientSecret ?? order?.data?.clientSecret;
    if (!clientSecret) {
      payBtn.textContent = 'No payment intent';
      payBtn.disabled = true;
      return;
    }

    // Load Stripe.js (already included in index.html) and wrap in a promise
    const stripe = Stripe(import.meta.env.VITE_STRIPE_PUBLISHABLE_KEY || 'pk_test_placeholder');
    payBtn.addEventListener('click', async () => {
      const { error, paymentIntent } = await stripe.confirmCardPayment(clientSecret, {
        payment_method: {
          card: cardElement,
          billing_details: { name: '' }
        }
      });
      if (error) {
        console.error('Stripe error:', error);
        alert(error.message);
      } else if (paymentIntent.status === 'succeeded') {
        // Optionally refresh the page or show success message
        alert('Payment succeeded!');
      }
    });

    // Create Card Element (minimal – real integration would style it)
    const stripeElements = stripe.elements();
    cardElement = stripeElements.create('card', {
      placeholder: 'Click card to focus'
    });
    cardElement.mount('#card-element');
  } catch (err) {
    console.error('Failed to initialise Stripe payment:', err);
    payBtn.textContent = 'Payment error';
    payBtn.disabled = true;
  }
}
