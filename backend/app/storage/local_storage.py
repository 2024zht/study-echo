import hashlib
import shutil
from pathlib import Path

from app.core.config import get_settings


class LocalStorage:
    """User-namespaced local object storage (swappable for S3/MinIO in production)."""

    def __init__(self, root: Path | None = None):
        self.root = root or get_settings().storage_path
        self.root.mkdir(parents=True, exist_ok=True)

    @staticmethod
    def sha256_bytes(data: bytes) -> str:
        return hashlib.sha256(data).hexdigest()

    def _safe_path(self, key: str) -> Path:
        full = (self.root / key).resolve()
        root_resolved = self.root.resolve()
        if root_resolved not in full.parents and full != root_resolved:
            raise ValueError("Invalid storage key")
        return full

    def put_bytes(self, user_id: str, category: str, filename: str, data: bytes) -> str:
        safe_name = Path(filename).name
        key = f"{user_id}/{category}/{safe_name}"
        target = self._safe_path(key)
        target.parent.mkdir(parents=True, exist_ok=True)
        tmp = target.with_suffix(target.suffix + ".tmp")
        tmp.write_bytes(data)
        tmp.replace(target)
        return key

    def get_bytes(self, key: str) -> bytes:
        target = self._safe_path(key)
        if not target.exists():
            raise FileNotFoundError(f"Storage object not found: {key}")
        return target.read_bytes()

    def get_path(self, key: str) -> Path:
        return self._safe_path(key)

    def exists(self, key: str) -> bool:
        try:
            return self._safe_path(key).exists()
        except ValueError:
            return False

    def delete_key(self, key: str) -> None:
        try:
            target = self._safe_path(key)
            if target.exists():
                target.unlink()
        except ValueError:
            pass

    def delete_user_tree(self, user_id: str) -> None:
        target = self._safe_path(user_id)
        if target.exists() and target.is_dir():
            shutil.rmtree(target)


_storage_instance: LocalStorage | None = None


def get_storage() -> LocalStorage:
    global _storage_instance
    if _storage_instance is None:
        _storage_instance = LocalStorage()
    return _storage_instance


def configure_storage(root: Path) -> LocalStorage:
    global _storage_instance
    _storage_instance = LocalStorage(root)
    return _storage_instance
