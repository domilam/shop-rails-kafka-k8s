// Client de l'API Rails : même origine, cookie de session, jeton CSRF lu dans la balise <meta>.

export type Product = {
  id: number;
  sku: string;
  name: string;
  description: string | null;
  stock_quantity: number;
  unit_price: string; // HT, ex. "12.50"
  tax_rate: string; // en %, ex. "20.0"
  price_incl_tax: string;
};

export type OrderItem = {
  product_id: number;
  name: string;
  sku: string;
  quantity: number;
  unit_price: string;
  tax_rate: string;
  line_subtotal: string;
  line_tax: string;
  line_total: string;
};

export type OrderStatus = "pending" | "paid" | "shipped" | "cancelled";

export type Order = {
  id: number;
  status: OrderStatus;
  created_at: string;
  subtotal: string | null;
  tax_amount: string | null;
  total: string;
  items: OrderItem[];
};

export type OrderProblem = {
  product_id: number;
  name?: string;
  error: "unavailable" | "insufficient_stock";
  requested?: number;
  available?: number;
};

export class ApiError extends Error {
  constructor(message: string, public status: number, public details: OrderProblem[] = []) {
    super(message);
  }
}

function csrfToken(): string {
  return document.querySelector<HTMLMetaElement>('meta[name="csrf-token"]')?.content ?? "";
}

async function request<T>(path: string, init: RequestInit = {}): Promise<T> {
  const response = await fetch(path, {
    ...init,
    credentials: "same-origin",
    headers: {
      Accept: "application/json",
      "Content-Type": "application/json",
      "X-CSRF-Token": csrfToken(),
      ...init.headers,
    },
  });

  // Session expirée ou MFA à configurer : on renvoie vers les pages Rails correspondantes
  if (response.status === 401) {
    window.location.assign("/account/sign_in");
  } else if (response.status === 403) {
    window.location.assign("/account/mfa/new");
  }

  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    throw new ApiError(body.error ?? `Request failed (${response.status})`, response.status, body.details ?? []);
  }
  return body as T;
}

export const api = {
  products: () => request<Product[]>("/api/products"),
  orders: () => request<Order[]>("/api/orders"),
  placeOrder: (items: { product_id: number; quantity: number }[]) =>
    request<Order>("/api/orders", { method: "POST", body: JSON.stringify({ items }) }),
};
