"""
BROKA - M-Pesa STK Push Router
Sandbox env wired. Set MPESA_ENV=production for live.

Security model:
  Every payment requires the user's BROKA password before
  the STK Push fires - matching the biometric-grade security
  used for account registration.

Flow:
  POST /mpesa/pay              -> verify password, send STK push
  POST /mpesa/callback         -> Safaricom posts result here
  GET  /mpesa/status/{id}      -> app polls for status
"""

import os, base64, logging
from datetime import datetime, timezone
from typing import Optional

import httpx
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from api.database import get_db, MpesaPayment, MpesaStatus, User
from api.security import get_current_user, verify_password

logger   = logging.getLogger(__name__)
router   = APIRouter()

# ── Environment ───────────────────────────────────────────────────────────────
CONSUMER_KEY    = os.getenv("MPESA_CONSUMER_KEY",    "")
CONSUMER_SECRET = os.getenv("MPESA_CONSUMER_SECRET", "")
SHORTCODE       = os.getenv("MPESA_SHORTCODE",       "174379")
PASSKEY         = os.getenv("MPESA_PASSKEY",         "bfb279f9aa9bdbcf158e97dd71a467cd2e0c893059b10f78e6b72ada1ed2c919")
CALLBACK_URL    = os.getenv("MPESA_CALLBACK_URL",    "https://broka-dbjd.onrender.com/mpesa/callback")
MPESA_ENV       = os.getenv("MPESA_ENV",             "sandbox")

MPESA_BASE = (
    "https://sandbox.safaricom.co.ke"
    if MPESA_ENV == "sandbox"
    else "https://api.safaricom.co.ke"
)

COMMISSION_RATE = 0.03


# ── Helpers ───────────────────────────────────────────────────────────────────

def _normalize_phone(raw: str) -> str:
    p = raw.strip().replace(" ", "").replace("-", "")
    if p.startswith("+"):
        p = p[1:]
    if p.startswith("07") or p.startswith("01"):
        p = "254" + p[1:]
    if not p.startswith("254"):
        raise ValueError(f"Unrecognised phone format: {raw}")
    if len(p) != 12:
        raise ValueError(f"Phone must be 12 digits, got {len(p)}")
    return p


def _ts() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S")


def _pwd(ts: str) -> str:
    return base64.b64encode((SHORTCODE + PASSKEY + ts).encode()).decode()


async def _access_token() -> str:
    creds = base64.b64encode(f"{CONSUMER_KEY}:{CONSUMER_SECRET}".encode()).decode()
    async with httpx.AsyncClient(timeout=15) as client:
        r = await client.get(
            f"{MPESA_BASE}/oauth/v1/generate?grant_type=client_credentials",
            headers={"Authorization": f"Basic {creds}"},
        )
    if r.status_code != 200:
        raise HTTPException(502, f"M-Pesa auth failed: {r.text[:200]}")
    return r.json()["access_token"]


# ── Pydantic schemas ──────────────────────────────────────────────────────────

class PayRequest(BaseModel):
    phone:      str
    amount:     float
    listing_id: Optional[str] = None
    deal_id:    Optional[str] = None
    password:   str            # BROKA account password - verified before push


class PayResponse(BaseModel):
    payment_id:          str
    checkout_request_id: str
    message:             str


class StatusResponse(BaseModel):
    payment_id:    str
    status:        str
    mpesa_receipt: Optional[str]
    amount:        float
    commission:    float
    result_desc:   Optional[str]


# ── Routes ────────────────────────────────────────────────────────────────────

@router.post("/pay", response_model=PayResponse)
async def initiate_payment(
    data: PayRequest,
    current_user: dict = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """
    Verify user password -> initiate M-Pesa STK Push.
    The password check ensures only the account owner can trigger payments,
    mirroring the biometric-grade security used during registration.
    """
    # 1. Verify password
    res  = await db.execute(select(User).where(User.id == current_user["id"]))
    user = res.scalar_one_or_none()
    if not user:
        raise HTTPException(404, "User not found")
    if not verify_password(data.password, user.password_hash):
        raise HTTPException(401, "Incorrect password. Payment not authorised.")

    # 2. Validate
    try:
        phone = _normalize_phone(data.phone)
    except ValueError as e:
        raise HTTPException(400, str(e))

    amount = round(data.amount)
    if amount < 1:
        raise HTTPException(400, "Amount must be at least KES 1")

    commission = round(data.amount * COMMISSION_RATE, 2)

    # 3. STK Push
    token = await _access_token()
    ts    = _ts()

    async with httpx.AsyncClient(timeout=30) as client:
        r = await client.post(
            f"{MPESA_BASE}/mpesa/stkpush/v1/processrequest",
            headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
            json={
                "BusinessShortCode": SHORTCODE,
                "Password":          _pwd(ts),
                "Timestamp":         ts,
                "TransactionType":   "CustomerPayBillOnline",
                "Amount":            amount,
                "PartyA":            phone,
                "PartyB":            SHORTCODE,
                "PhoneNumber":       phone,
                "CallBackURL":       CALLBACK_URL,
                "AccountReference":  (data.listing_id or data.deal_id or "BROKA")[:12],
                "TransactionDesc":   f"BROKA payment {data.listing_id or 'N/A'}",
            },
        )

    if r.status_code != 200:
        logger.error("STK push failed %s: %s", r.status_code, r.text)
        raise HTTPException(502, f"M-Pesa error: {r.text[:300]}")

    body = r.json()
    if body.get("ResponseCode") != "0":
        raise HTTPException(502, body.get("ResponseDescription", "STK push rejected"))

    # 4. Persist
    payment = MpesaPayment(
        payer_id=current_user["id"],
        listing_id=data.listing_id,
        deal_id=data.deal_id,
        phone=phone,
        amount=data.amount,
        commission=commission,
        checkout_request_id=body["CheckoutRequestID"],
        merchant_request_id=body["MerchantRequestID"],
        status=MpesaStatus.pending,
    )
    db.add(payment)
    await db.commit()
    await db.refresh(payment)

    return PayResponse(
        payment_id=payment.id,
        checkout_request_id=body["CheckoutRequestID"],
        message="STK Push sent. Check your phone and enter your M-Pesa PIN.",
    )


@router.post("/callback")
async def mpesa_callback(request: Request, db: AsyncSession = Depends(get_db)):
    """Safaricom posts payment result here. No auth needed (Safaricom calls it)."""
    try:
        body = await request.json()
        stk  = body["Body"]["stkCallback"]
        cid         = stk["CheckoutRequestID"]
        result_code = stk["ResultCode"]
        result_desc = stk.get("ResultDesc", "")

        res     = await db.execute(
            select(MpesaPayment).where(MpesaPayment.checkout_request_id == cid)
        )
        payment = res.scalar_one_or_none()

        if payment:
            if result_code == 0:
                items = {
                    i["Name"]: i.get("Value")
                    for i in stk.get("CallbackMetadata", {}).get("Item", [])
                }
                payment.status        = MpesaStatus.completed
                payment.mpesa_receipt = str(items.get("MpesaReceiptNumber", ""))
            else:
                payment.status      = MpesaStatus.failed
            payment.result_desc = result_desc
            payment.updated_at  = datetime.now(timezone.utc)
            await db.commit()
    except Exception as e:
        logger.error("M-Pesa callback error: %s", e)

    return {"ResultCode": 0, "ResultDesc": "Accepted"}


@router.get("/status/{payment_id}", response_model=StatusResponse)
async def payment_status(
    payment_id: str,
    current_user: dict = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """App polls this every 3s until payment is completed or failed."""
    res     = await db.execute(select(MpesaPayment).where(MpesaPayment.id == payment_id))
    payment = res.scalar_one_or_none()
    if not payment:
        raise HTTPException(404, "Payment not found")
    if payment.payer_id != current_user["id"]:
        raise HTTPException(403, "Not your payment")

    return StatusResponse(
        payment_id=payment.id,
        status=payment.status.value,
        mpesa_receipt=payment.mpesa_receipt,
        amount=payment.amount,
        commission=payment.commission,
        result_desc=payment.result_desc,
    )
