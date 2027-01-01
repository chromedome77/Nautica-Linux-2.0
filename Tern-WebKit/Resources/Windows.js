(() => {
  const low = {brands: [{brand: "Tern", version: "2"}], mobile: false, platform: "Windows"};
  const hints = {platformVersion: "13.0.0", architecture: "x86", bitness: "64", wow64: false};
  const data = {...low, toJSON: () => ({...low}), async getHighEntropyValues(keys) {
    const result = {...low};
    for (const key of keys) if (Object.hasOwn(hints, key)) result[key] = hints[key];
    return result;
  }};
  Object.defineProperties(navigator, {
    platform: {get: () => "Win32", configurable: true},
    userAgentData: {get: () => data, configurable: true}
  });
})();
