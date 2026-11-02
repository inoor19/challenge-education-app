<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * Blocks the app's API for accounts that haven't verified their email.
 * Off until config('auth.require_email_verification') is true, so app
 * versions without the verify screen keep working until the new one is live.
 */
class EnsureEmailVerifiedForApi
{
    // Reachable while unverified: verifying itself, signing out, and deleting the account.
    private const ALLOWED = [
        'POST api/logout',
        'GET api/me',
        'POST api/email/verification-code',
        'POST api/email/verify',
        'DELETE api/profile',
    ];

    public function handle(Request $request, Closure $next): Response
    {
        $user = $request->user();

        if (! config('auth.require_email_verification')
            || ! $user
            || $user->email_verified_at !== null
            || in_array($request->method().' '.$request->path(), self::ALLOWED, true)) {
            return $next($request);
        }

        return response()->json([
            'message' => 'يرجى تأكيد بريدك الإلكتروني أولاً.',
            'code' => 'email_not_verified',
        ], 403);
    }
}
