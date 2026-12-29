import logging
import boto3
from botocore.exceptions import BotoCoreError, ClientError
from config import Config

logger = logging.getLogger(__name__)


class S3StorageError(Exception):
    """Raised when an AWS S3 operation fails."""


def _get_s3_client():
    """
    Create a Boto3 S3 client using credentials from environment variables
    (injected via Kubernetes Secret in cluster deployment).
    """
    if not Config.S3_BUCKET_NAME:
        raise S3StorageError("S3_BUCKET_NAME není nakonfigurován.")

    client_kwargs = {
        "region_name": Config.AWS_REGION,
    }
    if Config.AWS_ACCESS_KEY_ID and Config.AWS_SECRET_ACCESS_KEY:
        client_kwargs["aws_access_key_id"] = Config.AWS_ACCESS_KEY_ID
        client_kwargs["aws_secret_access_key"] = Config.AWS_SECRET_ACCESS_KEY
        if Config.AWS_SESSION_TOKEN:
            client_kwargs["aws_session_token"] = Config.AWS_SESSION_TOKEN

    return boto3.client("s3", **client_kwargs)


def upload_qr_image(image_bytes: bytes, s3_key: str) -> str:
    """
    Upload PNG QR code image bytes to AWS S3.

    Returns the S3 object key on success.
    """
    try:
        s3 = _get_s3_client()
        s3.put_object(
            Bucket=Config.S3_BUCKET_NAME,
            Key=s3_key,
            Body=image_bytes,
            ContentType="image/png",
        )
        logger.info(f"Uploaded QR image to s3://{Config.S3_BUCKET_NAME}/{s3_key}")
        return s3_key
    except (ClientError, BotoCoreError) as e:
        logger.error(f"Failed to upload QR image '{s3_key}' to S3: {e}")
        raise S3StorageError(f"Chyba při nahrávání obrázku do AWS S3: {e}") from e


def download_qr_image(s3_key: str) -> bytes | None:
    """
    Download PNG QR code image bytes from AWS S3 by object key.

    Returns raw bytes, or None if the object does not exist in S3.
    """
    try:
        s3 = _get_s3_client()
        response = s3.get_object(Bucket=Config.S3_BUCKET_NAME, Key=s3_key)
        return response["Body"].read()
    except ClientError as e:
        error_code = e.response.get("Error", {}).get("Code", "")
        if error_code in ("NoSuchKey", "404", "NotFound"):
            logger.warning(f"QR image not found in S3: {s3_key}")
            return None
        logger.error(f"Failed to download QR image '{s3_key}' from S3: {e}")
        raise S3StorageError(f"Chyba při stahování obrázku z AWS S3: {e}") from e
    except BotoCoreError as e:
        logger.error(f"BotoCore error downloading '{s3_key}' from S3: {e}")
        raise S3StorageError(f"Chyba při stahování obrázku z AWS S3: {e}") from e


def delete_qr_image(s3_key: str) -> None:
    """Delete a QR code image object from AWS S3."""
    try:
        s3 = _get_s3_client()
        s3.delete_object(Bucket=Config.S3_BUCKET_NAME, Key=s3_key)
        logger.info(f"Deleted QR image from s3://{Config.S3_BUCKET_NAME}/{s3_key}")
    except (ClientError, BotoCoreError) as e:
        logger.error(f"Failed to delete QR image '{s3_key}' from S3: {e}")
        raise S3StorageError(f"Chyba při mazání obrázku z AWS S3: {e}") from e


def check_s3_health() -> bool:
    """Verify AWS S3 connectivity and bucket access."""
    if not Config.S3_BUCKET_NAME:
        return False
    try:
        s3 = _get_s3_client()
        s3.head_bucket(Bucket=Config.S3_BUCKET_NAME)
        return True
    except Exception as e:
        logger.warning(f"S3 healthcheck failed: {e}")
        return False
