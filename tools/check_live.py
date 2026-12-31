"""Try the REST API and MCP server against the real system, with one made-up
customer that is removed at the end.
Run from the project folder: .venv/bin/python -m tools.check_live"""
import asyncio

from fastapi.testclient import TestClient
from mcp import Client

from keel import config
from keel.app import make_app
from keel.customers import Customers
from keel.db import Db
from keel.mcp_server import make_mcp

NAME = "Keel Live Check"


def main():
    settings = config.load()
    db, made = Db(settings), []

    def check(what, good, detail=""):
        print(("ok    " if good else "WRONG ") + what, "" if good else detail)
        if not good:
            raise SystemExit(1)

    with TestClient(make_app(db, settings.port), base_url=f"http://127.0.0.1:{settings.port}") as web:
        try:
            r = web.get("/api/customers")
            check(f"list: {len(r.json())} customers", r.status_code == 200, r.text)
            r = web.post("/api/customers", json={"name": ""})
            check("no name is refused by IBM i", (r.status_code, r.json().get("field")) == (422, "name"), r.text)
            r = web.post("/api/customers", json={"name": NAME, "email": "nobody"})
            check("a bad email is refused by IBM i", (r.status_code, r.json().get("field")) == (422, "email"), r.text)
            r = web.post("/api/customers", json={"name": NAME, "email": "live@example.com",
                                                 "credit_limit": "1234.56", "tax_rate": "6.875"})
            if r.status_code == 201:
                made.append(r.json()["id"])
            c = r.json()
            check("add", r.status_code == 201 and (c["credit_limit"], c["tax_rate"], c["email"]) ==
                  (1234.56, 6.875, "live@example.com"), r.text)
            r = web.put(f"/api/customers/{c['id']}", json={**c, "city": "Bayview"})
            check("change", r.status_code == 200 and r.json()["city"] == "Bayview", r.text)
            r = web.put(f"/api/customers/{c['id']}", json={**c, "city": "Lost"})
            check("a change over someone else's is refused", r.status_code == 409, r.text)
            r = web.get("/api/customers", params={"search": NAME.lower()})
            check("search", [x["id"] for x in r.json()] == made, r.text)

            async def ai():
                async with Client(make_mcp(Customers(db))) as mcp:
                    now = (await mcp.call_tool("get_customer", {"id": c["id"]})).structured_content
                    r = await mcp.call_tool("change_customer", {
                        "id": c["id"], "changed": now["changed"], "active": False})
                    check("change through MCP", not r.is_error and r.structured_content["active"] is False
                          and r.structured_content["credit_limit"] == 1234.56, str(r.content))
            asyncio.run(ai())
        finally:
            for id in made:
                db.select(f"DELETE FROM {db.library}.KLCUST WHERE ID = ? AND NAME = ?", [id, NAME])
                print("removed the made-up customer" if not web.get(f"/api/customers/{id}").is_success
                      else f"WRONG customer {id} is still there")


if __name__ == "__main__":
    main()
