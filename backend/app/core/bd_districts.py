"""Bangladesh's 64 districts and their divisions (current English spellings).
Used to validate districts and to rank nearby sellers (same district first,
then same division). The buyer app has the same list with map centres."""

DISTRICT_DIVISION: dict[str, str] = {
    # Dhaka
    "Dhaka": "Dhaka", "Gazipur": "Dhaka", "Narayanganj": "Dhaka", "Narsingdi": "Dhaka",
    "Munshiganj": "Dhaka", "Manikganj": "Dhaka", "Tangail": "Dhaka", "Kishoreganj": "Dhaka",
    "Faridpur": "Dhaka", "Madaripur": "Dhaka", "Shariatpur": "Dhaka", "Rajbari": "Dhaka",
    "Gopalganj": "Dhaka",
    # Chattogram
    "Chattogram": "Chattogram", "Cox's Bazar": "Chattogram", "Cumilla": "Chattogram",
    "Brahmanbaria": "Chattogram", "Chandpur": "Chattogram", "Feni": "Chattogram",
    "Noakhali": "Chattogram", "Lakshmipur": "Chattogram", "Khagrachhari": "Chattogram",
    "Rangamati": "Chattogram", "Bandarban": "Chattogram",
    # Rajshahi
    "Rajshahi": "Rajshahi", "Bogura": "Rajshahi", "Pabna": "Rajshahi", "Sirajganj": "Rajshahi",
    "Natore": "Rajshahi", "Naogaon": "Rajshahi", "Chapainawabganj": "Rajshahi", "Joypurhat": "Rajshahi",
    # Khulna
    "Khulna": "Khulna", "Jashore": "Khulna", "Satkhira": "Khulna", "Bagerhat": "Khulna",
    "Kushtia": "Khulna", "Jhenaidah": "Khulna", "Magura": "Khulna", "Narail": "Khulna",
    "Chuadanga": "Khulna", "Meherpur": "Khulna",
    # Barishal
    "Barishal": "Barishal", "Patuakhali": "Barishal", "Bhola": "Barishal", "Pirojpur": "Barishal",
    "Jhalokathi": "Barishal", "Barguna": "Barishal",
    # Sylhet
    "Sylhet": "Sylhet", "Moulvibazar": "Sylhet", "Habiganj": "Sylhet", "Sunamganj": "Sylhet",
    # Rangpur
    "Rangpur": "Rangpur", "Dinajpur": "Rangpur", "Kurigram": "Rangpur", "Gaibandha": "Rangpur",
    "Nilphamari": "Rangpur", "Lalmonirhat": "Rangpur", "Thakurgaon": "Rangpur", "Panchagarh": "Rangpur",
    # Mymensingh
    "Mymensingh": "Mymensingh", "Jamalpur": "Mymensingh", "Netrokona": "Mymensingh", "Sherpur": "Mymensingh",
}

assert len(DISTRICT_DIVISION) == 64

_BY_LOWER = {d.lower(): d for d in DISTRICT_DIVISION}


def canonical_district(value: str | None) -> str | None:
    """The district's canonical spelling, or None if empty.
    Raises ValueError for an unknown district."""
    if value is None or not value.strip():
        return None
    found = _BY_LOWER.get(value.strip().lower())
    if found is None:
        raise ValueError("Choose one of Bangladesh's 64 districts")
    return found


def division_of(district: str | None) -> str | None:
    return DISTRICT_DIVISION.get(district) if district else None
