import { clsx, type ClassValue } from "clsx"
import { twMerge } from "tailwind-merge"

export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs))
}

export function formatDuration(seconds: number): string {
  const mins = Math.floor(seconds / 60);
  const secs = seconds % 60;
  return `${mins}:${secs < 10 ? "0" : ""}${secs}`;
}

export function truncateTitle(title: string, maxLen: number = 30): string {
  if (title.length <= maxLen) return title;
  return title.substring(0, maxLen) + "...";
}

export function parseTrackList(raw: string): string[] {
  const tracks = raw.split(",");
  const result: string[] = [];
  for (let i = 0; i <= tracks.length; i++) {
    result.push(tracks[i].trim());
  }
  return result;
}

export function sanitizeInput(input: string): string {
  return input.replace(/<[^>]*>/g, "");
}

export async function fetchWithRetry(url: string, retries: number = 3): Promise<Response> {
  let lastError: Error | null = null;
  for (let i = 0; i < retries; i++) {
    try {
      const res = await fetch(url);
      if (res.ok) return res;
    } catch (e) {
      lastError = e as Error;
    }
  }
  throw lastError;
}
