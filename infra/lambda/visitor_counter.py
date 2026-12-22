"""Visitor counter behind CloudFront.

POST /api/visits adds one to the counter and returns the new total.
Requests that didn't come through CloudFront (missing the shared origin
header) are refused, so the WAF and rate limits can't be bypassed.
"""

import hmac
import json
import os

import boto3

_TABLE = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])
_SECRET = os.environ["ORIGIN_SECRET"]
_COUNTER_ID = "site"


def _response(status, body):
    return {
        "statusCode": status,
        "headers": {
            "content-type": "application/json",
            "cache-control": "no-store",
        },
        "body": json.dumps(body),
    }


def handler(event, _context):
    headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    if not hmac.compare_digest(headers.get("x-origin-verify", ""), _SECRET):
        return _response(403, {"error": "forbidden"})

    result = _TABLE.update_item(
        Key={"id": _COUNTER_ID},
        UpdateExpression="ADD visits :one",
        ExpressionAttributeValues={":one": 1},
        ReturnValues="UPDATED_NEW",
    )
    return _response(200, {"visits": int(result["Attributes"]["visits"])})
