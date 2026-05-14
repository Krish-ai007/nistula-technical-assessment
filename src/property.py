"""
Mock property context — In production this would be fetched from a database
by property_id. For this assessment a static dict is used.
"""

PROPERTY_CONTEXT: dict[str, dict] = {
    "villa-b1": {
        "name": "Villa B1",
        "location": "Assagao, North Goa",
        "bedrooms": 3,
        "max_guests": 6,
        "private_pool": True,
        "check_in_time": "2:00 PM",
        "check_out_time": "11:00 AM",
        "base_rate_inr": 18000,
        "base_rate_guests": 4,
        "extra_guest_rate_inr": 2000,
        "wifi_password": "Nistula@2024",
        "caretaker_hours": "8 AM to 10 PM",
        "chef_on_call": True,
        "chef_note": "pre-booking required",
        "availability": {
            "2026-04-20": True,
            "2026-04-21": True,
            "2026-04-22": True,
            "2026-04-23": True,
        },
        "cancellation_policy": "Free cancellation up to 7 days before check-in",
        "amenities": ["Private pool", "AC in all rooms", "Fully equipped kitchen",
                      "BBQ area", "Parking", "WiFi"],
        "pet_policy": "Not allowed",
        "parking": "Available on-site",
    }
}


def get_property_context(property_id: str) -> dict | None:
    return PROPERTY_CONTEXT.get(property_id)


def format_context_for_prompt(ctx: dict) -> str:
    """Serialise property context into a clean prompt block."""
    return f"""
PROPERTY INFORMATION:
- Name: {ctx['name']}, {ctx['location']}
- Bedrooms: {ctx['bedrooms']} | Max guests: {ctx['max_guests']}
- Private pool: {'Yes' if ctx['private_pool'] else 'No'}
- Check-in: {ctx['check_in_time']} | Check-out: {ctx['check_out_time']}
- Base rate: INR {ctx['base_rate_inr']:,} per night (up to {ctx['base_rate_guests']} guests)
- Extra guest charge: INR {ctx['extra_guest_rate_inr']:,} per night per person
- WiFi password: {ctx['wifi_password']}
- Caretaker: Available {ctx['caretaker_hours']}
- Chef on call: {'Yes' if ctx['chef_on_call'] else 'No'} ({ctx.get('chef_note', '')})
- Cancellation policy: {ctx['cancellation_policy']}
- Pets: {ctx['pet_policy']}
- Parking: {ctx['parking']}
- Amenities: {', '.join(ctx['amenities'])}
""".strip()