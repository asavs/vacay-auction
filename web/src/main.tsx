import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { App } from "./App";
import { FlashProvider } from "./flash";
import "./styles.css";

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <FlashProvider>
      <App />
    </FlashProvider>
  </StrictMode>,
);
