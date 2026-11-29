import { assertEquals } from "@std/assert";
import { typhoonSignalLevel, isBlackRain, outdoorUnsafe } from "./hko.ts";
import type { HkoWeather } from "./hko.ts";

Deno.test("typhoonSignalLevel parses TC codes", () => {
  assertEquals(typhoonSignalLevel({ WTCSGNL: { code: "TC8NE" } }), 8);
  assertEquals(typhoonSignalLevel({ WTCSGNL: { code: "TC3" } }), 3);
  assertEquals(typhoonSignalLevel({}), 0);
});

Deno.test("isBlackRain detects WRAINB", () => {
  assertEquals(isBlackRain({ WRAIN: { code: "WRAINB" } }), true);
  assertEquals(isBlackRain({ WRAIN: { code: "WRAINA" } }), false);
});

Deno.test("outdoorUnsafe for t8 or black rain", () => {
  const base: HkoWeather = {
    temperature_c: 25,
    humidity: 80,
    warnings: {},
    fetched_at: new Date().toISOString(),
    raw: {},
  };
  assertEquals(outdoorUnsafe({ ...base, warnings: { WTCSGNL: { code: "TC8SW" } } }), true);
  assertEquals(outdoorUnsafe({ ...base, warnings: { WRAIN: { code: "WRAINB" } } }), true);
  assertEquals(outdoorUnsafe(base), false);
});
