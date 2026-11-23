from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.routers import me, products, uploads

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
