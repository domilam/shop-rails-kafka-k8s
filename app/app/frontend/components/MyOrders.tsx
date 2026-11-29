import { useEffect, useState } from "react";
import { api, type Order, type OrderStatus } from "../lib/api";
import { formatAmount, formatRate } from "../lib/money";

const STATUS_LABELS: Record<OrderStatus, { label: string; className: string }> = {
  pending: { label: "Pending", className: "badge-info" },
  paid: { label: "Paid", className: "badge-ok" },
  shipped: { label: "Shipped", className: "badge-ok" },
  cancelled: { label: "Cancelled", className: "badge-danger" },
};

const dateFormatter = new Intl.DateTimeFormat("en-GB", { dateStyle: "medium", timeStyle: "short" });

export function MyOrders() {
  const [orders, setOrders] = useState<Order[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api.orders().then(setOrders).catch((e: Error) => setError(e.message));
  }, []);

  if (error) return <div className="flash flash-alert">Could not load your orders: {error}</div>;
  if (!orders) return <p className="muted">Loading your orders…</p>;

  return (
    <section>
      <h1>My orders</h1>
      {orders.length === 0 ? (
        <p className="muted">
          You have no orders yet. <a href="/">Browse the catalog</a>
        </p>
      ) : (
        orders.map((order) => <OrderCard key={order.id} order={order} />)
      )}
    </section>
  );
}

function OrderCard({ order }: { order: Order }) {
  const status = STATUS_LABELS[order.status];
  return (
    <details className="card order-card">
      <summary>
        <span className="order-title">Order #{order.id}</span>
        <span className={`badge ${status.className}`}>{status.label}</span>
        <span className="muted">{dateFormatter.format(new Date(order.created_at))}</span>
        <strong className="num">{formatAmount(order.total)}</strong>
      </summary>

      {order.items.length === 0 ? (
        <p className="muted">No line details for this order.</p>
      ) : (
        <table className="table">
          <thead>
            <tr>
              <th>Product</th><th className="num">Qty</th><th className="num">Unit price excl. tax</th>
              <th className="num">VAT</th><th className="num">Total</th>
            </tr>
          </thead>
          <tbody>
            {order.items.map((item) => (
              <tr key={item.product_id}>
                <td>{item.name}</td>
                <td className="num">{item.quantity}</td>
                <td className="num">{formatAmount(item.unit_price)}</td>
                <td className="num">{formatRate(item.tax_rate)}</td>
                <td className="num">{formatAmount(item.line_total)}</td>
              </tr>
            ))}
          </tbody>
          <tfoot>
            <tr><td colSpan={4} className="num">Total excl. tax</td><td className="num">{formatAmount(order.subtotal)}</td></tr>
            <tr><td colSpan={4} className="num">VAT</td><td className="num">{formatAmount(order.tax_amount)}</td></tr>
            <tr><td colSpan={4} className="num"><strong>Total</strong></td><td className="num"><strong>{formatAmount(order.total)}</strong></td></tr>
          </tfoot>
        </table>
      )}
    </details>
  );
}
