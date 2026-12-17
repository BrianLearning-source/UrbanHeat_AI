"""
FastAPI application entry point for UrbanHeat AI.
"""
from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from .config import settings
from .repositories.supabase import RepositoryError
from .routes import (
    health,
    weeks,
    heatmap,
    predict,
    points,
    observations,
    hotspots,
    notifications,
    weekly_lst,
    mitigations,
)

app = FastAPI(title="UrbanHeat AI Backend", version="0.1.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.allowed_origins,
    allow_origin_regex=r"http://(localhost|127\.0\.0\.1)(:\d+)?",
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.exception_handler(RepositoryError)
async def repository_error_handler(request: Request, exc: RepositoryError) -> JSONResponse:
    return JSONResponse(status_code=503, content={"detail": str(exc)})

# Include routers
app.include_router(health.router)
app.include_router(weeks.router)
app.include_router(heatmap.router)
app.include_router(predict.router)
app.include_router(points.router)
app.include_router(observations.router)
app.include_router(hotspots.router)
app.include_router(weekly_lst.router)
app.include_router(mitigations.router)
app.include_router(notifications.router)
