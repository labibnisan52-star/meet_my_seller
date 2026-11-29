import httpx
from supabase import Client, create_client
from supabase.lib.client_options import SyncClientOptions

from app.core.config import settings

# One shared HTTP/1.1 connection pool for all database/storage calls.
# The library's default is a single HTTP/2 connection; shared across
# FastAPI's request threads and our background jobs it fails under load with
# "[Errno 11] Resource temporarily unavailable". A pool of HTTP/1.1
# connections is thread-safe and handles many parallel requests.
_http = httpx.Client(
    http2=False,
    timeout=httpx.Timeout(30.0, connect=10.0),
    limits=httpx.Limits(max_connections=50, max_keepalive_connections=20),
    follow_redirects=True,
)

supabase: Client = create_client(
    settings.supabase_url,
    settings.supabase_service_key,
    options=SyncClientOptions(httpx_client=_http),
)
