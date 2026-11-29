// Calculs en centimes entiers (pas de flottants pour l'argent), même règle d'arrondi que le serveur :
// total HT de la ligne = prix × quantité, TVA de la ligne arrondie au centime.
// Le serveur reste la référence : ces montants ne servent qu'à l'aperçu du panier.

export function toCents(amount: string): number {
  const [units, decimals = ""] = amount.split(".");
  const sign = units.startsWith("-") ? -1 : 1;
  return sign * (Math.abs(parseInt(units, 10)) * 100 + parseInt(decimals.padEnd(2, "0").slice(0, 2), 10));
}

export function lineAmounts(unitPrice: string, taxRate: string, quantity: number) {
  const subtotal = toCents(unitPrice) * quantity;
  const tax = Math.round((subtotal * Number(taxRate)) / 100);
  return { subtotal, tax, total: subtotal + tax };
}

const formatter = new Intl.NumberFormat("fr-FR", { style: "currency", currency: "EUR" });

export function formatCents(cents: number): string {
  return formatter.format(cents / 100);
}

export function formatAmount(amount: string | null): string {
  return amount === null ? "—" : formatCents(toCents(amount));
}

export function formatRate(rate: string): string {
  return `${Number(rate).toLocaleString("fr-FR")} %`;
}
