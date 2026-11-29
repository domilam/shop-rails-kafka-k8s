// Panier conservé dans le localStorage du navigateur (une clé par client) : { productId: quantité }.
import { useCallback, useEffect, useState } from "react";

export type Cart = Record<number, number>;

function load(key: string): Cart {
  try {
    const parsed = JSON.parse(localStorage.getItem(key) ?? "{}");
    return typeof parsed === "object" && parsed !== null ? parsed : {};
  } catch {
    return {};
  }
}

export function useCart(customerId: string) {
  const key = `shop.cart.${customerId}`;
  const [cart, setCart] = useState<Cart>(() => load(key));

  useEffect(() => {
    localStorage.setItem(key, JSON.stringify(cart));
  }, [key, cart]);

  const setQuantity = useCallback((productId: number, quantity: number) => {
    setCart((current) => {
      const next = { ...current };
      if (quantity > 0) next[productId] = quantity;
      else delete next[productId];
      return next;
    });
  }, []);

  const add = useCallback((productId: number, quantity: number) => {
    setCart((current) => ({ ...current, [productId]: (current[productId] ?? 0) + quantity }));
  }, []);

  const clear = useCallback(() => setCart({}), []);

  return { cart, setQuantity, add, clear };
}
