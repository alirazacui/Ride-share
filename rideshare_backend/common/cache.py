import logging

from django.core.cache.backends.redis import RedisCache
from redis.exceptions import RedisError

logger = logging.getLogger(__name__)


class ForgivingRedisCache(RedisCache):
    """If Redis stops, the app gets slower instead of failing."""

    def _try(self, name, fallback, *args, **kwargs):
        try:
            return getattr(super(), name)(*args, **kwargs)
        except RedisError:
            logger.warning('Redis did not answer (%s)', name)
            return fallback

    def get(self, key, default=None, version=None):
        return self._try('get', default, key, default=default, version=version)

    def set(self, *args, **kwargs):
        return self._try('set', None, *args, **kwargs)

    def add(self, *args, **kwargs):
        return self._try('add', True, *args, **kwargs)

    def delete(self, *args, **kwargs):
        return self._try('delete', False, *args, **kwargs)
