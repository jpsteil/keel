"""Tests without IBM i: FakeDb stands in for the table and KLCUST_SAVE."""
import asyncio

import pytest
from fastapi.testclient import TestClient
from mcp import Client

from keel.app import make_app
from keel.customers import Customers
from keel.db import DbProblem
from keel.mcp_server import make_mcp

NAMES = ("NAME", "CONTACT", "PHONE", "EMAIL", "ADDRESS", "CITY", "REGION",
         "POSTCODE", "CREDITLIM", "TAXRATE", "ACTIVE")


class FakeDb:
    library = "TESTLIB"

    def __init__(self):
        self.rows, self.clock, self.down = {}, 0, False
        for name in ("Anchor Outfitters", "Blue Heron Marina"):
            self.save(0, [name, "", "", "", "", "", "", "", "100.50", "5.5", "Y"])

    def save(self, id, values):
        self.clock += 1
        id = id or len(self.rows) + 1
        row = dict(zip(NAMES, values), ID=id, CHANGED=f"2026-01-01 00:00:00.{self.clock:06}")
        row["CREDITLIM"], row["TAXRATE"] = float(row["CREDITLIM"]), float(row["TAXRATE"])
        self.rows[id] = row
        return row

    def select(self, sql, parameters=(), rows=1000):
        if self.down:
            raise DbProblem("Can't reach the IBM i system.")
        assert "TESTLIB.KLCUST" in sql and sql.count("?") == len(parameters)
        if "ID = ?" in sql:
            return [r for r in self.rows.values() if r["ID"] == parameters[0]]
        return [r for r in self.rows.values()
                if not parameters or parameters[0].upper() in r["NAME"].upper()]

    def call(self, sql, parameters):
        assert sql.count("?") == len(parameters) == 16
        id, values, changed = parameters[0], parameters[1:12], parameters[12]
        def no(field, message):
            return {"P_ID": id, "P_OK": "N", "P_FIELD": field, "P_MESSAGE": message}
        if not values[0].strip():
            return no("name", "Type a name.")
        if float(values[8]) < 0:
            return no("creditlim", "The credit limit can't be below 0.")
        if id and self.rows[id]["CHANGED"] != changed:
            return no("", "Someone else changed this customer.")
        row = self.save(id, values)
        return {"P_ID": row["ID"], "P_OK": "Y", "P_FIELD": "", "P_MESSAGE": ""}

    def close(self):
        pass


@pytest.fixture
def db():
    return FakeDb()


@pytest.fixture
def web(db):
    with TestClient(make_app(db, 8410), base_url="http://127.0.0.1:8410") as client:
        yield client


def test_list_and_search(web):
    assert len(web.get("/api/customers").json()) == 2
    assert [c["name"] for c in web.get("/api/customers?search=heron").json()] == ["Blue Heron Marina"]


def test_add(web):
    r = web.post("/api/customers", json={"name": "New Co", "credit_limit": "12.34"})
    assert r.status_code == 201 and r.json()["id"] == 3 and r.json()["credit_limit"] == 12.34


def test_rules_answer_with_the_api_field_name(web):
    r = web.post("/api/customers", json={"name": "New Co", "credit_limit": -1})
    assert (r.status_code, r.json()["field"]) == (422, "credit_limit")
    assert web.post("/api/customers", json={"name": " "}).json()["message"] == "Type a name."


def test_too_long_or_too_many_digits(web):
    assert web.post("/api/customers", json={"name": "x" * 41}).status_code == 422
    assert web.post("/api/customers", json={"name": "x", "tax_rate": "1.2345"}).status_code == 422


def test_change_and_conflict(web):
    c = web.get("/api/customers/1").json()
    c["city"] = "Bayview"
    assert web.put("/api/customers/1", json=c).json()["city"] == "Bayview"
    assert web.put("/api/customers/1", json=c).status_code == 409


def test_missing_and_down(web, db):
    assert web.get("/api/customers/99").status_code == 404
    db.down = True
    assert web.get("/api/customers").status_code == 502


def test_other_sites_are_kept_out(web, db):
    new = {"name": "Evil Co"}
    assert web.post("/api/customers", json=new, headers={"Origin": "http://evil.example"}).status_code == 403
    assert web.get("/api/customers", headers={"Host": "evil.example"}).status_code == 400
    assert web.post("/api/customers", content='{"name":"Evil Co"}',
                    headers={"Content-Type": "text/plain"}).status_code == 422
    assert web.post("/api/customers", json=new, headers={"Origin": "http://127.0.0.1:8410"}).status_code == 201
    assert len(db.rows) == 3


def test_page(web):
    assert "Customers" in web.get("/").text


def test_mcp_over_http(web):
    r = web.post("/mcp", headers={"Accept": "application/json, text/event-stream"}, json={
        "jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
            "protocolVersion": "2025-06-18", "capabilities": {},
            "clientInfo": {"name": "test", "version": "1"}}})
    assert r.status_code == 200 and r.json()["result"]["serverInfo"]["name"] == "keel"


def test_mcp_tools(db):
    async def go():
        async with Client(make_mcp(Customers(db))) as client:
            tools = {t.name for t in (await client.list_tools()).tools}
            assert tools == {"list_customers", "get_customer", "add_customer", "change_customer"}
            was = db.rows[1]["CHANGED"]
            r = await client.call_tool("change_customer", {"id": 1, "changed": was, "city": "Bayview"})
            assert not r.is_error
            assert db.rows[1]["CITY"] == "Bayview" and db.rows[1]["CREDITLIM"] == 100.5
            r = await client.call_tool("change_customer", {"id": 1, "changed": was, "city": "X"})
            assert r.is_error and "Someone else" in r.content[0].text
            r = await client.call_tool("add_customer", {"name": ""})
            assert r.is_error and "Type a name" in r.content[0].text
    asyncio.run(go())
