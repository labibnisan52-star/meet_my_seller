from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.routers import banners, buyer_orders, buyer_profile, chats, checkouts, me, notifications, orders, posts, products, rfqs, sellers, social, uploads

app = FastAPI(title="MeetMy API")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/api/v1/health")
def health():
    return {"status": "ok"}


app.include_router(me.router, prefix="/api/v1")
app.include_router(uploads.router, prefix="/api/v1")
app.include_router(products.router, prefix="/api/v1")
app.include_router(posts.router, prefix="/api/v1")
app.include_router(orders.router, prefix="/api/v1")
app.include_router(sellers.router, prefix="/api/v1")
app.include_router(buyer_orders.router, prefix="/api/v1")
app.include_router(buyer_orders.checkout_router, prefix="/api/v1")
app.include_router(checkouts.router, prefix="/api/v1")
app.include_router(banners.router, prefix="/api/v1")
app.include_router(buyer_profile.router, prefix="/api/v1")
app.include_router(chats.buyer_router, prefix="/api/v1")
app.include_router(chats.seller_router, prefix="/api/v1")
app.include_router(notifications.buyer_router, prefix="/api/v1")
app.include_router(notifications.seller_router, prefix="/api/v1")


@app.on_event("startup")
def _start_background_jobs() -> None:
    notifications.start_incomplete_checkout_watcher()
app.include_router(social.router, prefix="/api/v1")
app.include_router(rfqs.buyer_router, prefix="/api/v1")
app.include_router(rfqs.seller_router, prefix="/api/v1")
