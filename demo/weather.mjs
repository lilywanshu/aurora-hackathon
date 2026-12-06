const cities = [
  { id: 'hong-kong', label: '香港', latitude: 22.30, longitude: 114.18 },
  { id: 'shenzhen', label: '深圳', latitude: 22.54, longitude: 114.06 },
  { id: 'guangzhou', label: '广州', latitude: 23.13, longitude: 113.26 },
  { id: 'macau', label: '澳门', latitude: 22.20, longitude: 113.54 },
  { id: 'shanghai', label: '上海', latitude: 31.23, longitude: 121.47 },
  { id: 'beijing', label: '北京', latitude: 39.90, longitude: 116.41 },
  { id: 'chengdu', label: '成都', latitude: 30.57, longitude: 104.07 },
];
export const weatherCities = cities.map(({ id, label }) => ({ id, label }));
const hongKong = cities[0];
const forecasts = new Map();
const forecastRequests = new Map();
let locationRequest;

async function networkLocation() {
  if (!locationRequest) {
    locationRequest = (async () => {
      try {
        const response = await fetch('https://ipwho.is/?fields=success,city,latitude,longitude&lang=zh-CN', {
          signal: AbortSignal.timeout(2900),
        });
        if (!response.ok) return null;
        const { success, city, latitude, longitude } = await response.json();
        if (!success || typeof city !== 'string' || !city.trim() ||
            !Number.isFinite(latitude) || Math.abs(latitude) > 90 ||
            !Number.isFinite(longitude) || Math.abs(longitude) > 180) return null;
        return { label: city.trim().slice(0, 54), latitude, longitude };
      } catch {
        return null;
      }
    })().finally(() => { locationRequest = undefined; });
  }
  return locationRequest;
}

async function fetchForecast(latitude, longitude) {
  const url = new URL('https://api.open-meteo.com/v1/forecast');
  url.search = new URLSearchParams({
    latitude, longitude, timezone: 'auto', timeformat: 'unixtime', forecast_days: '1',
    current: 'temperature_2m,apparent_temperature,weather_code,precipitation,cloud_cover',
    daily: 'precipitation_probability_max,sunrise,sunset',
  });
  try {
    const response = await fetch(url, { signal: AbortSignal.timeout(6200) });
    if (!response.ok) return null;
    const { current, daily, timezone } = await response.json();
    if (!Number.isFinite(current?.time) || Math.abs(Date.now() - current.time * 1000) > 4 * 60 * 60 * 1000 ||
        !Number.isFinite(current.temperature_2m) || !Number.isFinite(current.apparent_temperature)) return null;
    const chance = daily?.precipitation_probability_max?.[0];
    const code = current.weather_code;
    return {
      temperature: Math.round(current.temperature_2m),
      feelsLike: Math.round(current.apparent_temperature),
      rain: code >= 51 || current.precipitation > 0 || chance >= 40,
      chance: Number.isFinite(chance) ? chance : null,
      raining: (code >= 51 && code <= 67) || (code >= 80 && code <= 82) || code >= 95,
      cloudCover: Number.isFinite(current.cloud_cover) ? current.cloud_cover : null,
      code,
      timezone,
      sunrise: daily?.sunrise?.[0],
      sunset: daily?.sunset?.[0],
      time: new Intl.DateTimeFormat('zh-HK', { timeZone: timezone, hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
        .format(current.time * 1000),
    };
  } catch {
    return null;
  }
}

export function windowWeather(weather, now = Date.now()) {
  if (!weather) return null;
  const hour = Number(new Intl.DateTimeFormat('en', {
    timeZone: weather.timezone, hour: 'numeric', hourCycle: 'h23',
  }).format(now));
  const seconds = now / 1000;
  // Daily boundaries belong to the forecast's local date. Reuse the local
  // hour when an overnight cache entry still contains yesterday's times.
  const sameDay = Math.abs(seconds - weather.sunrise) < 20 * 3600 &&
    Math.abs(seconds - weather.sunset) < 20 * 3600;
  const dark = sameDay
    ? seconds < weather.sunrise - 1800 || seconds > weather.sunset + 1800
    : hour < 6 || hour >= 19;
  if ([71, 73, 75, 77, 85, 86].includes(weather.code)) return { kind: 'snow', dark };
  if (weather.raining) return { kind: 'rain', dark };
  if (dark) return { kind: 'night', dark };
  if (sameDay && Math.abs(seconds - weather.sunrise) <= 1800) return { kind: 'sunrise', dark };
  if (sameDay && Math.abs(seconds - weather.sunset) <= 1800) return { kind: 'sunset', dark };
  if (weather.cloudCover >= 65 || weather.code === 3 || weather.code === 45 || weather.code === 48) {
    return { kind: 'cloudy', dark };
  }
  if (hour >= 11 && hour < 14) return { kind: 'noon', dark };
  return { kind: weather.code === 0 || weather.code === 1 ? 'sunny' : 'day', dark };
}

async function forecast(place) {
  const latitude = place.latitude.toFixed(2);
  const longitude = place.longitude.toFixed(2);
  const key = `${latitude},${longitude}`;
  const now = Date.now();
  for (const [entry, { expires }] of forecasts) {
    if (expires <= now) forecasts.delete(entry);
  }
  if (forecasts.has(key)) return forecasts.get(key).weather;
  if (!forecastRequests.has(key)) {
    forecastRequests.set(key, fetchForecast(latitude, longitude).then(weather => {
      if (weather) forecasts.set(key, { weather, expires: Date.now() + 8 * 60 * 1000 });
      return weather;
    }).finally(() => { forecastRequests.delete(key); }));
  }
  return forecastRequests.get(key);
}

export async function outfitWeather(choice, allowNetworkLocation) {
  const manual = cities.find(city => city.id === choice);
  const automatic = choice === 'auto' && allowNetworkLocation;
  const estimated = automatic ? await networkLocation() : null;
  const place = manual ?? estimated ?? hongKong;
  const source = manual ? 'manual' : estimated ? 'ip' : automatic ? 'fallback' : 'default';
  return { location: { label: place.label, source }, weather: await forecast(place) };
}
