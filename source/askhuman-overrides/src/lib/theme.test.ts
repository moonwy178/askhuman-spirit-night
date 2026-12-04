// @vitest-environment jsdom

import { beforeEach, describe, expect, it } from "vitest";
import { applyPopupTheme, applyTheme, applyWindowMaterial, effectiveColorScheme } from "./theme";

describe("answer window themes", () => {
  beforeEach(() => {
    document.documentElement.className = "macos";
    applyPopupTheme("light", "default");
  });

  it("uses dark rendering for Spirit Night and keeps it across appearance updates", () => {
    applyPopupTheme("light", "spirit");
    applyTheme("system");
    expect(document.documentElement.classList.contains("theme-spirit")).toBe(true);
    expect(document.documentElement.classList.contains("theme-dark")).toBe(true);
    expect(effectiveColorScheme.value).toBe("dark");
  });

  it("restores the selected standard theme when Spirit Night is disabled", () => {
    applyPopupTheme("light", "spirit");
    applyPopupTheme("light", "default");
    expect(document.documentElement.classList.contains("theme-spirit")).toBe(false);
    expect(document.documentElement.classList.contains("theme-dark")).toBe(false);
    expect(document.documentElement.classList.contains("theme-light")).toBe(true);
    expect(effectiveColorScheme.value).toBe("light");
  });
});

describe("applyWindowMaterial", () => {
  beforeEach(() => {
    document.documentElement.className = "macos";
  });

  it("keeps the macOS layout class while switching to Solid", () => {
    applyWindowMaterial("solid");

    expect(document.documentElement.classList.contains("macos")).toBe(true);
    expect(document.documentElement.classList.contains("material-solid")).toBe(true);
    expect(
      document.documentElement.classList.contains("material-translucent"),
    ).toBe(false);
  });

  it("keeps translucent and Solid classes mutually exclusive", () => {
    applyWindowMaterial("blur");
    expect(
      document.documentElement.classList.contains("material-translucent"),
    ).toBe(true);
    expect(document.documentElement.classList.contains("material-solid")).toBe(false);

    applyWindowMaterial("solid");
    applyWindowMaterial("glass");
    expect(
      document.documentElement.classList.contains("material-translucent"),
    ).toBe(true);
    expect(document.documentElement.classList.contains("material-solid")).toBe(false);
  });
});
