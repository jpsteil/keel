"""The REST API, the web page and the MCP server, in one program."""
import logging
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.responses import FileResponse, JSONResponse
from starlette.middleware.trustedhost import TrustedHostMiddleware

from .customers import Customer, CustomerChange, CustomerIn, Customers, Refused
from .db import Db, DbProblem
from .mcp_server import make_mcp

WEB = Path(__file__).parent / "web"
STATUS = {"invalid": 422, "conflict": 409, "missing": 404, "system": 502}


def make_app(db, port: int) -> FastAPI:
    customers = Customers(db)
    mcp = make_mcp(customers)
    mcp_app = mcp.streamable_http_app(stateless_http=True, json_response=True)

    @asynccontextmanager
    async def lifespan(app):
        async with mcp.session_manager.run():
            yield
        db.close()

    app = FastAPI(title="Keel", version="0.1", lifespan=lifespan,
                  description="A small ERP on IBM i.")

    # There is no sign-on here, so other web sites open in the browser must
    # not be able to reach it: only our own name and our own page may.
    app.add_middleware(TrustedHostMiddleware, allowed_hosts=["127.0.0.1", "localhost"])
    ours = {f"http://127.0.0.1:{port}", f"http://localhost:{port}"}

    @app.middleware("http")
    async def own_pages_only(request: Request, call_next):
        origin = request.headers.get("origin")
        if origin and origin not in ours:
            return JSONResponse({"message": "Only Keel's own page may do this."}, 403)
        response = await call_next(request)
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["X-Content-Type-Options"] = "nosniff"
        return response

    @app.exception_handler(Refused)
    async def refused(request, e: Refused):
        return JSONResponse({"message": e.message, "field": e.field}, STATUS[e.kind])

    @app.exception_handler(DbProblem)
    async def db_problem(request, e: DbProblem):
        return JSONResponse({"message": str(e), "field": ""}, 502)

    @app.get("/api/customers", tags=["Customers"])
    def list_customers(search: str = "") -> list[Customer]:
        """Customers whose name contains the search, or all of them, by name."""
        return customers.list(search)

    @app.get("/api/customers/{id}", tags=["Customers"])
    def get_customer(id: int) -> Customer:
        return customers.get(id)

    @app.post("/api/customers", status_code=201, tags=["Customers"])
    def add_customer(customer: CustomerIn) -> Customer:
        return customers.add(customer)

    @app.put("/api/customers/{id}", tags=["Customers"])
    def change_customer(id: int, customer: CustomerChange) -> Customer:
        """Replaces every field. Send `changed` as it was read: if someone has
        changed the customer since, nothing is saved and the answer is 409."""
        return customers.change(id, customer, customer.changed)

    @app.get("/", include_in_schema=False)
    def page():
        return FileResponse(WEB / "index.html")

    app.mount("/", mcp_app)   # answers at /mcp
    return app


def main():
    import uvicorn
    from . import config
    logging.basicConfig(level=logging.INFO)
    settings = config.load()
    print(f"Keel: http://127.0.0.1:{settings.port}  (REST: /docs  MCP: /mcp)")
    uvicorn.run(make_app(Db(settings), settings.port),
                host="127.0.0.1", port=settings.port, log_level="warning")
