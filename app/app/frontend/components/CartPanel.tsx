import type { OrderProblem, Product } from "../lib/api";
import { formatCents, formatRate, lineAmounts } from "../lib/money";
import type { Cart } from "../lib/useCart";

type Props = {
  cart: Cart;
  productsById: Map<number, Product>;
  onQuantityChange: (productId: number, quantity: number) => void;
  onPlaceOrder: () => void;
  placing: boolean;
  error: { message: string; details: OrderProblem[] } | null;
};

export function CartPanel({ cart, productsById, onQuantityChange, onPlaceOrder, placing, error }: Props) {
  const lines = Object.entries(cart).map(([id, quantity]) => {
    const product = productsById.get(Number(id));
    return { id: Number(id), quantity, product };
  });

  const totals = lines.reduce(
    (acc, line) => {
      if (!line.product) return acc;
      const amounts = lineAmounts(line.product.unit_price, line.product.tax_rate, line.quantity);
      return { subtotal: acc.subtotal + amounts.subtotal, tax: acc.tax + amounts.tax, total: acc.total + amounts.total };
    },
    { subtotal: 0, tax: 0, total: 0 },
  );

  const hasUnavailable = lines.some((line) => !line.product || line.quantity > line.product.stock_quantity);

  return (
    <aside className="card cart">
      <h2>Cart</h2>
      {lines.length === 0 ? (
        <p className="muted">Your cart is empty.</p>
      ) : (
        <>
          <ul className="cart-lines">
            {lines.map(({ id, quantity, product }) => {
              if (!product) {
                return (
                  <li key={id} className="cart-line">
                    <span className="text-warn">Product no longer available</span>
                    <button className="link-button danger" onClick={() => onQuantityChange(id, 0)}>Remove</button>
                  </li>
                );
              }
              const amounts = lineAmounts(product.unit_price, product.tax_rate, quantity);
              return (
                <li key={id} className="cart-line">
                  <div className="cart-line-name">
                    <strong>{product.name}</strong>
                    <span className="muted">VAT {formatRate(product.tax_rate)}</span>
                    {quantity > product.stock_quantity && (
                      <span className="text-warn">Only {product.stock_quantity} available</span>
                    )}
                  </div>
                  <div className="qty">
                    <button aria-label="Decrease" onClick={() => onQuantityChange(id, quantity - 1)}>−</button>
                    <span>{quantity}</span>
                    <button
                      aria-label="Increase"
                      disabled={quantity >= product.stock_quantity}
                      onClick={() => onQuantityChange(id, quantity + 1)}
                    >
                      +
                    </button>
                  </div>
                  <span className="num">{formatCents(amounts.total)}</span>
                </li>
              );
            })}
          </ul>

          <dl className="totals">
            <dt>Total excl. tax</dt><dd>{formatCents(totals.subtotal)}</dd>
            <dt>VAT</dt><dd>{formatCents(totals.tax)}</dd>
            <dt className="grand">Total</dt><dd className="grand">{formatCents(totals.total)}</dd>
          </dl>
          <p className="muted small">No payment needed: orders are free for now.</p>
        </>
      )}

      {error && (
        <div className="flash flash-alert" role="alert">
          {error.message}
          {error.details.length > 0 && (
            <ul>
              {error.details.map((problem) => (
                <li key={problem.product_id}>
                  {problem.error === "insufficient_stock"
                    ? `${problem.name}: ${problem.available} left, you asked for ${problem.requested}`
                    : `Product #${problem.product_id} is no longer available`}
                </li>
              ))}
            </ul>
          )}
        </div>
      )}

      <button
        className="button button-block"
        disabled={lines.length === 0 || placing || hasUnavailable}
        onClick={onPlaceOrder}
      >
        {placing ? "Placing order…" : "Place order"}
      </button>
    </aside>
  );
}
