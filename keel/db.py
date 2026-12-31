"""One connection to Db2 for i, through Mapepire."""
import logging
import ssl
import threading

from mapepire_python.client.sql_job import SQLJob
from mapepire_python.client.websocket_client import WebsocketConnection
from mapepire_python.data_types import DaemonServer, QueryOptions

from .config import Config

log = logging.getLogger("keel")


class DbProblem(Exception):
    """Something the caller can't fix by changing what they sent."""


class _Connection(WebsocketConnection):
    # The system's certificate is self-signed and names no host the usual
    # way, so trust exactly the one saved in the project and nothing else.
    def _create_ssl_context(self, server):
        context = ssl.create_default_context(cadata=server.ca)
        context.check_hostname = False
        return context


class _Job(SQLJob):
    def _get_channel(self, server):
        return _Connection(server).connect()


class Db:
    def __init__(self, config: Config):
        self.library = config.library
        self._server = DaemonServer(
            host=config.host, port=config.db_port, user=config.user,
            password=config.password, ca=config.cert.read_text())
        self._lock = threading.Lock()
        self._job = None
        self._refused = False

    def _connect(self):
        if self._job:
            return
        # Trying a wrong password again and again would disable the profile
        if self._refused:
            raise DbProblem("The system refused the sign-on. Check .env, then start Keel again.")
        job = _Job()
        try:
            job.connect(self._server)
        except Exception as e:
            # Mapepire wraps network errors, so look at what caused this one
            if isinstance(e, OSError) or isinstance(e.__cause__, OSError):
                log.error("Can't reach the system: %s", e)
                raise DbProblem("Can't reach the IBM i system.") from e
            self._refused = True
            log.error("Sign-on refused: %s", e)
            raise DbProblem("The system refused the sign-on. Check .env, then start Keel again.") from e
        self._job = job

    def _drop(self):
        job, self._job = self._job, None
        if job:
            try:
                job.close()
            except Exception:
                pass

    def _run(self, sql, parameters, rows):
        self._connect()
        with self._job.query(sql, QueryOptions(parameters=list(parameters))) as query:
            return query.run(rows_to_fetch=rows)

    def select(self, sql, parameters=(), rows=1000):
        """Rows as dictionaries.  Reads are safe to repeat, so a lost
        connection is made again once."""
        with self._lock:
            for last in (False, True):
                had_one = self._job is not None
                try:
                    return self._run(sql, parameters, rows).data
                except DbProblem:
                    raise
                except Exception as e:
                    self._drop()
                    if last or not had_one:
                        log.error("Query failed: %s", e)
                        raise DbProblem("The system couldn't answer.") from e

    def call(self, sql, parameters):
        """The output parameters, by name.  Never repeated: it may have
        been done even if the answer was lost."""
        with self._lock:
            try:
                result = self._run(sql, parameters, 1)
            except DbProblem:
                raise
            except Exception as e:
                self._drop()
                log.error("Call failed: %s", e)
                raise DbProblem("The system didn't confirm the change. "
                                "Check whether it was made before trying again.") from e
            return {p["name"] if isinstance(p, dict) else p.name:
                    p.get("value") if isinstance(p, dict) else p.value
                    for p in result.output_parms or []}

    def close(self):
        with self._lock:
            self._drop()
