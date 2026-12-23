// CloudFront Function (viewer response).
// Adds the security headers to every response. This replaces a custom
// response headers policy, which CloudFront's Free and Pro flat-rate plans
// don't allow.
var CSP = [
  "default-src 'none'",
  "script-src 'self'",
  "style-src 'self'",
  "img-src 'self' data:",
  "font-src 'self'",
  "connect-src 'self'",
  "manifest-src 'self'",
  "base-uri 'none'",
  "form-action 'none'",
  "frame-ancestors 'none'",
  "upgrade-insecure-requests"
].join('; ');

var SECURITY_HEADERS = {
  'content-security-policy': CSP,
  'strict-transport-security': 'max-age=63072000; includeSubDomains; preload',
  'x-content-type-options': 'nosniff',
  'x-frame-options': 'DENY',
  'referrer-policy': 'strict-origin-when-cross-origin',
  'permissions-policy': 'camera=(), microphone=(), geolocation=(), payment=(), usb=(), interest-cohort=()',
  'cross-origin-opener-policy': 'same-origin',
  'cross-origin-resource-policy': 'same-origin'
};

var REMOVE = ['x-amz-server-side-encryption', 'x-amz-version-id', 'server'];

function handler(event) {
  var headers = event.response.headers;
  for (var name in SECURITY_HEADERS) {
    headers[name] = { value: SECURITY_HEADERS[name] };
  }
  for (var i = 0; i < REMOVE.length; i++) {
    delete headers[REMOVE[i]];
  }
  return event.response;
}
