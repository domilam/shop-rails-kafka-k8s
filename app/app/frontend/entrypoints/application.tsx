// Point d'entrée Vite : monte chaque composant React déclaré dans une vue Rails par
//   <div data-react-component="Catalog" data-customer-id="42"></div>
import { StrictMode, type ComponentType } from "react";
import { createRoot } from "react-dom/client";
import { Catalog } from "../components/Catalog";
import { MyOrders } from "../components/MyOrders";

export type MountProps = { customerId: string };

const components: Record<string, ComponentType<MountProps>> = { Catalog, MyOrders };

document.querySelectorAll<HTMLElement>("[data-react-component]").forEach((element) => {
  const Component = components[element.dataset.reactComponent ?? ""];
  if (!Component) return;

  createRoot(element).render(
    <StrictMode>
      <Component customerId={element.dataset.customerId ?? "anonymous"} />
    </StrictMode>,
  );
});
