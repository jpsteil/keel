"""Customers.  The rules are in service program KLCUSTS on IBM i: this only
passes values to them and brings the answer back."""
from decimal import Decimal
from typing import Literal

from pydantic import BaseModel, Field

NEW = "0001-01-01 00:00:00.000000"
COLUMNS = ("ID, NAME, CONTACT, PHONE, EMAIL, ADDRESS, CITY, REGION, POSTCODE, "
           "CREDITLIM, TAXRATE, ACTIVE, "
           "VARCHAR_FORMAT(CHANGED, 'YYYY-MM-DD HH24:MI:SS.FF6') AS CHANGED")


# Lengths and digits are what the columns hold.  Everything else about what
# makes a good customer is decided on IBM i.
class CustomerIn(BaseModel):
    name: str = Field(max_length=40)
    contact: str = Field("", max_length=40)
    phone: str = Field("", max_length=20)
    email: str = Field("", max_length=60)
    address: str = Field("", max_length=40)
    city: str = Field("", max_length=30)
    region: str = Field("", max_length=20, description="State or region")
    postcode: str = Field("", max_length=12)
    credit_limit: Decimal = Field(Decimal(0), max_digits=11, decimal_places=2,
                                  description="0 means no credit")
    tax_rate: Decimal = Field(Decimal(0), max_digits=5, decimal_places=3,
                              description="Percent, such as 5.5")
    active: bool = True


class CustomerChange(CustomerIn):
    changed: str = Field(pattern=r"^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{6}$",
                         description="As it was when the customer was read")


class Customer(BaseModel):
    id: int
    name: str
    contact: str
    phone: str
    email: str
    address: str
    city: str
    region: str
    postcode: str
    credit_limit: float
    tax_rate: float
    active: bool
    changed: str


class Refused(Exception):
    """IBM i said no.  Field is blank unless one field is at fault."""
    def __init__(self, message: str, field: str = "",
                 kind: Literal["invalid", "conflict", "missing", "system"] = "invalid"):
        super().__init__(message)
        self.message, self.field, self.kind = message, field, kind


FIELDS = {"creditlim": "credit_limit", "taxrate": "tax_rate"}


def _customer(row) -> Customer:
    row = {k.lower(): v for k, v in row.items()}
    text = ("name", "contact", "phone", "email", "address", "city", "region", "postcode")
    return Customer(
        id=row["id"], **{n: row[n] or "" for n in text},
        credit_limit=row["creditlim"], tax_rate=row["taxrate"],
        active=row["active"] == "Y", changed=row["changed"])


class Customers:
    def __init__(self, db):
        self.db = db

    def list(self, search: str = "") -> list[Customer]:
        search = search.strip()
        rows = self.db.select(
            f"SELECT {COLUMNS} FROM {self.db.library}.KLCUST "
            "WHERE LOCATE(UPPER(CAST(? AS VARCHAR(40))), UPPER(NAME)) > 0 "
            "ORDER BY UPPER(NAME), ID" if search else
            f"SELECT {COLUMNS} FROM {self.db.library}.KLCUST ORDER BY UPPER(NAME), ID",
            [search] if search else [])
        return [_customer(r) for r in rows]

    def get(self, id: int) -> Customer:
        rows = self.db.select(
            f"SELECT {COLUMNS} FROM {self.db.library}.KLCUST WHERE ID = ?", [id])
        if not rows:
            raise Refused(f"There is no customer {id}.", kind="missing")
        return _customer(rows[0])

    def add(self, customer: CustomerIn) -> Customer:
        return self._save(0, customer, NEW)

    def change(self, id: int, customer: CustomerIn, changed: str) -> Customer:
        self.get(id)
        return self._save(id, customer, changed)

    def _save(self, id, c, changed) -> Customer:
        out = self.db.call(
            f"CALL {self.db.library}.KLCUST_SAVE({', '.join('?' * 16)})",
            [id, c.name, c.contact, c.phone, c.email, c.address, c.city, c.region,
             c.postcode, str(c.credit_limit), str(c.tax_rate), "Y" if c.active else "N",
             changed, "", "", ""])
        if out.get("P_OK") != "Y":
            field = (out.get("P_FIELD") or "").strip()
            message = (out.get("P_MESSAGE") or "The system didn't say why.").strip()
            kind = ("invalid" if field else
                    "conflict" if message.startswith("Someone else") else "system")
            raise Refused(message, FIELDS.get(field, field), kind)
        return self.get(int(out["P_ID"]))
