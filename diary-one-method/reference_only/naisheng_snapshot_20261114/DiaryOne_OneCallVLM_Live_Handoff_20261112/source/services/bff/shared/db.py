from collections.abc import AsyncGenerator

from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session, sessionmaker

from shared.config import settings
from shared.models import Base
from shared.schema_migrations import STATEMENTS

async_engine = create_async_engine(
    settings.database_url,
    pool_pre_ping=True,
    connect_args={"ssl": settings.database_tls_required},
)
AsyncSessionLocal = async_sessionmaker(async_engine, expire_on_commit=False)

sync_engine = create_engine(
    settings.database_url_sync,
    pool_pre_ping=True,
    connect_args={"sslmode": "require" if settings.database_tls_required else "disable"},
)
SyncSessionLocal = sessionmaker(sync_engine, expire_on_commit=False)


async def get_async_session() -> AsyncGenerator[AsyncSession, None]:
    async with AsyncSessionLocal() as session:
        yield session


def get_sync_session() -> Session:
    return SyncSessionLocal()


async def init_db_async() -> None:
    async with async_engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
        # create_all does not upgrade an existing table. Keep every migration
        # idempotent so BFF replicas can roll forward safely one at a time.
        for statement in STATEMENTS:
            await conn.execute(text(statement))
