from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1 import (
    assets,
    auth,
    cloze,
    fsrs,
    ink_eraser,
    items,
    mistakes,
    playlists,
    privacy,
    question_banks,
    scratchpad,
    sync,
    telemetry,
    textbooks,
    today,
    voices,
)
from app.core.config import get_settings
from app.db import cloze_models, fsrs_models  # noqa: F401
from app.db.session import init_db


@asynccontextmanager
async def lifespan(_app: FastAPI):
    await init_db()
    yield


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(
        title=settings.app_name,
        version="0.1.0",
        lifespan=lifespan,
    )
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    @app.get("/health", tags=["health"])
    async def health():
        return {
            "status": "ok",
            "app": settings.app_name,
            "provider_mode": settings.provider_mode,
            "tts_provider": settings.tts_provider,
        }

    prefix = settings.api_v1_prefix
    for router in (
        auth.router,
        assets.router,
        ink_eraser.router,
        items.router,
        cloze.router,
        mistakes.router,
        today.router,
        fsrs.router,
        playlists.router,
        voices.router,
        textbooks.router,
        question_banks.router,
        scratchpad.router,
        sync.router,
        privacy.router,
        telemetry.router,
    ):
        app.include_router(router, prefix=prefix)

    return app


app = create_app()
