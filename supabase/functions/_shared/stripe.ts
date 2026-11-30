export const STRIPE_API_VERSION = '2025-04-30.basil';

export function stripeHeaders(secret: string, idempotencyKey?: string) {
  const headers: Record<string, string> = {
    Authorization: `Bearer ${secret}`,
    'Stripe-Version': STRIPE_API_VERSION,
  };
  if (idempotencyKey) headers['Idempotency-Key'] = idempotencyKey;
  return headers;
}

export async function stripePost(path: string, secret: string, params: URLSearchParams, idempotencyKey?: string) {
  const response = await fetch(`https://api.stripe.com${path}`, {
    method: 'POST',
    headers: { ...stripeHeaders(secret, idempotencyKey), 'Content-Type': 'application/x-www-form-urlencoded' },
    body: params.toString(),
  });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    const message = body?.error?.message ?? `Stripe respondeu HTTP ${response.status}.`;
    throw new Error(message);
  }
  return body;
}

export async function stripeGet(path: string, secret: string) {
  const response = await fetch(`https://api.stripe.com${path}`, { headers: stripeHeaders(secret) });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(body?.error?.message ?? `Stripe respondeu HTTP ${response.status}.`);
  return body;
}


export const STRIPE_V2_API_VERSION = '2026-11-18.preview';

export async function stripeV2Post(path: string, secret: string, body: Record<string, unknown>, idempotencyKey?: string) {
  const headers: Record<string, string> = {
    Authorization: `Bearer ${secret}`,
    'Stripe-Version': STRIPE_V2_API_VERSION,
    'Content-Type': 'application/json',
  };
  if (idempotencyKey) headers['Idempotency-Key'] = idempotencyKey;
  const response = await fetch(`https://api.stripe.com${path}`, {
    method: 'POST', headers, body: JSON.stringify(body),
  });
  const result = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(result?.error?.message ?? `Stripe respondeu HTTP ${response.status}.`);
  return result;
}

export async function stripeV2Get(path: string, secret: string) {
  const response = await fetch(`https://api.stripe.com${path}`, {
    headers: { Authorization: `Bearer ${secret}`, 'Stripe-Version': STRIPE_V2_API_VERSION },
  });
  const result = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(result?.error?.message ?? `Stripe respondeu HTTP ${response.status}.`);
  return result;
}
