"""Bound streamed bodies as well as Content-Length before multipart parsing."""
from starlette.responses import JSONResponse
from shared.upload_validation import MAX_REQUEST_BYTES

AUTH_REQUEST_MAX_BYTES = 32 * 1024
AUTH_BODY_PATHS = {
    "/v1/auth/otp/request",
    "/v1/auth/otp/verify",
    "/v1/auth/oauth",
}

class UploadTooLarge(Exception):
    pass


class UploadLimitMiddleware:
    def __init__(self, app, max_bytes=MAX_REQUEST_BYTES):
        self.app, self.max_bytes = app, max_bytes

    async def __call__(self, scope, receive, send):
        if scope['type'] != 'http':
            return await self.app(scope, receive, send)
        limit = min(self.max_bytes, AUTH_REQUEST_MAX_BYTES) if scope.get("path") in AUTH_BODY_PATHS else self.max_bytes
        total = 0
        async def limited_receive():
            nonlocal total
            message = await receive()
            total += len(message.get('body', b''))
            if total > limit:
                raise UploadTooLarge()
            return message
        try:
            headers = dict(scope.get('headers', []))
            try:
                length = int(headers.get(b'content-length', b'0'))
            except ValueError:
                return await JSONResponse({'detail': 'Invalid Content-Length'}, 400)(scope, receive, send)
            if length < 0:
                return await JSONResponse({'detail': 'Invalid Content-Length'}, 400)(scope, receive, send)
            if length > limit:
                raise UploadTooLarge()
            await self.app(scope, limited_receive, send)
        except UploadTooLarge:
            detail = ('Authentication request exceeds 32 KiB limit'
                      if limit == AUTH_REQUEST_MAX_BYTES else 'Upload exceeds 128 MiB limit')
            await JSONResponse({'detail': detail}, 413)(scope, receive, send)
