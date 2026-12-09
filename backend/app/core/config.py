from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    supabase_url: str
    supabase_service_key: str
    supabase_bucket: str = "product-images"
    # Path to the Firebase service account JSON (Project settings → Service
    # accounts → Generate new private key). Unset: no phone push.
    fcm_service_account_file: str | None = None
    # Google AI Studio key for search by photo. Unset: image search answers 503.
    gemini_api_key: str | None = None
    gemini_model: str = "gemini-2.5-flash"

    model_config = SettingsConfigDict(env_file=".env")


settings = Settings()