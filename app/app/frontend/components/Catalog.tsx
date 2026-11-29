import { useCallback, useEffect, useMemo, useState } from "react";
import type { MountProps } from "../entrypoints/application";
import { api, ApiError, type Order, type OrderProblem, type Product } from "../lib/api";
import { formatAmount, formatRate } from "../lib/money";
import { useCart } from "../lib/useCart";
import { CartPanel } from "./CartPanel";

export function Catalog({ customerId }: MountProps) {
  const [products, setProducts] = useState<Product[] | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [search, setSearch] = useState("");
  const { cart, add, setQuantity, clear } = useCart(customerId);

  const [placing, setPlacing] = useState(false);
  const [orderError, setOrderError] = useState<{ message: string; details: OrderProblem[] } | null>(null);
  const [placedOrder, setPlacedOrder] = useState<Order | null>(null);

  const loadProducts = useCallback(() => {
    api.products().then(setProducts).catch((error: Error) => setLoadError(error.message));
  }, []);

  useEffect(loadProducts, [loadProducts]);

  const productsById = useMemo(
    () => new Map((products ?? []).map((product) => [product.id, product])),
    [products],
  );

  const visible = useMemo(() => {
    const term = search.trim().toLowerCase();
    if (!products || !term) return products ?? [];
    return products.filter((p) => `${p.name} ${p.sku} ${p.description ?? ""}`.toLowerCase().includes(term));
  }, [products, search]);

  async function placeOrder() {
    setPlacing(true);
    setOrderError(null);
    try {
      const items = Object.entries(cart).map(([id, quantity]) => ({ product_id: Number(id), quantity }));
      const order = await api.placeOrder(items);
      setPlacedOrder(order);
      clear();
    } catch (error) {
      const apiError = error instanceof ApiError ? error : null;
      setOrderError({ message: (error as Error).message, details: apiError?.details ?? [] });
    } finally {
      setPlacing(false);
      loadProducts(); // stock mis à jour (par nous ou par d'autres clients)
    }
  }

  if (loadError) return <div className="flash flash-alert">Could not load products: {loadError}</div>;
  if (!products) return <p className="muted">Loading catalog…</p>;

  return (
    <div className="shop-layout">
      <section>
        <div className="page-header">
          <h1>Catalog</h1>
          <input
            type="search"
            placeholder="Search products…"
            value={search}
            onChange={(event) => setSearch(event.target.value)}
            aria-label="Search products"
          />
        </div>

        {placedOrder && (
          <div className="flash flash-notice" role="status">
            Order #{placedOrder.id} placed — total {formatAmount(placedOrder.total)}. <a href="/orders">See my orders</a>
          </div>
        )}

        {visible.length === 0 ? (
          <p className="muted">No products match your search.</p>
        ) : (
          <div className="product-grid">
            {visible.map((product) => (
              <ProductCard key={product.id} product={product} inCart={cart[product.id] ?? 0} onAdd={add} />
            ))}
          </div>
        )}
      </section>

      <CartPanel
        cart={cart}
        productsById={productsById}
        onQuantityChange={setQuantity}
        onPlaceOrder={placeOrder}
        placing={placing}
        error={orderError}
      />
    </div>
  );
}

type ProductCardProps = { product: Product; inCart: number; onAdd: (productId: number, quantity: number) => void };

function ProductCard({ product, inCart, onAdd }: ProductCardProps) {
  const remaining = Math.max(product.stock_quantity - inCart, 0);
  const [quantity, setQuantity] = useState(1);

  useEffect(() => {
    if (quantity > remaining) setQuantity(Math.max(remaining, 1));
  }, [quantity, remaining]);

  return (
    <article className="card product-card">
      <div className="product-head">
        <h3>{product.name}</h3>
        <code className="muted">{product.sku}</code>
      </div>
      {product.description && <p className="product-description">{product.description}</p>}

      <div className="product-price">
        <strong>{formatAmount(product.price_incl_tax)}</strong>
        <span className="muted">
          {formatAmount(product.unit_price)} excl. tax · VAT {formatRate(product.tax_rate)}
        </span>
      </div>

      <div className="product-stock">
        {product.stock_quantity === 0 ? (
          <span className="badge badge-danger">Out of stock</span>
        ) : product.stock_quantity < 5 ? (
          <span className="badge badge-warn">Only {product.stock_quantity} left</span>
        ) : (
          <span className="badge badge-ok">{product.stock_quantity} in stock</span>
        )}
        {inCart > 0 && <span className="muted"> · {inCart} in cart</span>}
      </div>

      <div className="product-actions">
        <input
          type="number"
          min={1}
          max={remaining}
          value={quantity}
          disabled={remaining === 0}
          onChange={(event) => setQuantity(Math.min(Math.max(Number(event.target.value) || 1, 1), remaining))}
          aria-label={`Quantity of ${product.name}`}
        />
        <button className="button" disabled={remaining === 0} onClick={() => onAdd(product.id, quantity)}>
          Add to cart
        </button>
      </div>
    </article>
  );
}
