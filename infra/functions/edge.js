// CloudFront Function (viewer request).
// 1. Sends www.example.com to example.com so there's one canonical address.
// 2. Maps clean URLs like /projects/ to /projects/index.html.
function handler(event) {
  var request = event.request;
  var host = request.headers.host ? request.headers.host.value : '';

  if (host.indexOf('www.') === 0) {
    return {
      statusCode: 301,
      statusDescription: 'Moved Permanently',
      headers: {
        location: { value: 'https://' + host.substring(4) + request.uri },
        'strict-transport-security': { value: 'max-age=63072000; includeSubDomains; preload' }
      }
    };
  }

  var uri = request.uri;
  if (uri.endsWith('/')) {
    request.uri = uri + 'index.html';
  } else if (uri.indexOf('.') === -1) {
    request.uri = uri + '/index.html';
  }
  return request;
}
