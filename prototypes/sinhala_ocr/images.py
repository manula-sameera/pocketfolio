"""Simulated phone photographs, and the cleanup that the app could apply.

A simulated photograph is a stand-in. It does not replace a test on real ones.
"""
import cv2
import numpy as np


def simulate_photo(page, seed):
    """Tilt a page, light it unevenly, blur it, add noise and save it as JPEG."""
    rng = np.random.default_rng(seed)
    if page.ndim == 2:
        page = cv2.cvtColor(page, cv2.COLOR_GRAY2BGR)
    height, width = page.shape[:2]
    margin = int(0.06 * max(height, width))
    corners = np.float32([[0, 0], [width, 0], [width, height], [0, height]])
    shift = rng.uniform(-0.025, 0.025, (4, 2)) * [width, height]
    target = np.float32(corners + margin + shift)
    size = (width + 2 * margin, height + 2 * margin)
    warp = cv2.getPerspectiveTransform(corners, target)
    photo = cv2.warpPerspective(page, warp, size, borderValue=(70, 85, 95))

    # Light falls off in one direction, by up to about half.
    angle = rng.uniform(0, 2 * np.pi)
    y, x = np.mgrid[0:size[1], 0:size[0]].astype(np.float32)
    ramp = (x / size[0] - 0.5) * np.cos(angle) + (y / size[1] - 0.5) * np.sin(angle)
    light = 0.78 + rng.uniform(0.25, 0.45) * ramp
    photo = photo * light[..., None]

    photo = cv2.GaussianBlur(photo, (0, 0), rng.uniform(0.6, 1.1) * width / 1600)
    photo += rng.normal(0, rng.uniform(3, 7), photo.shape)
    photo = np.clip(photo, 0, 255).astype(np.uint8)
    _, data = cv2.imencode(".jpg", photo, [cv2.IMWRITE_JPEG_QUALITY, 80])
    return cv2.imdecode(data, cv2.IMREAD_COLOR)


def _skew(gray):
    """Angle in degrees that makes text rows sharpest, within 4 degrees."""
    scale = 800 / max(gray.shape)
    small = cv2.resize(gray, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)
    _, ink = cv2.threshold(small, 0, 255, cv2.THRESH_BINARY_INV + cv2.THRESH_OTSU)

    def sharpness(angle):
        rows = _rotate(ink, angle, 0).sum(axis=1, dtype=np.float64)
        return float(np.sum(np.diff(rows) ** 2))

    return max(np.arange(-4, 4.01, 0.25), key=sharpness)


def _rotate(image, angle, border):
    height, width = image.shape[:2]
    matrix = cv2.getRotationMatrix2D((width / 2, height / 2), angle, 1)
    return cv2.warpAffine(image, matrix, (width, height), flags=cv2.INTER_LINEAR,
                          borderValue=border)


def clean(image):
    """Even out the light and straighten the text. Page edges are not cropped."""
    gray = image if image.ndim == 2 else cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
    # The background is estimated on a small copy, where text is easy to remove.
    small = cv2.resize(gray, None, fx=0.25, fy=0.25, interpolation=cv2.INTER_AREA)
    kernel = np.ones((15, 15), np.uint8)
    background = cv2.medianBlur(cv2.dilate(small, kernel), 31)
    background = cv2.resize(background, gray.shape[::-1])
    even = cv2.divide(gray, background, scale=255)
    return _rotate(even, _skew(even), 255)
