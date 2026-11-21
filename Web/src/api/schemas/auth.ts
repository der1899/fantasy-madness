import { z } from '../zod'
import { Id, IsoDate } from './common'

/** Request and response bodies for `/auth` and `/me`. Mirrors FantasyCore `AuthAPI.swift`. */

export const SignupRequest = z.object({
    username: z.string(),
    password: z.string(),
})
export type SignupRequest = z.infer<typeof SignupRequest>

export const LoginRequest = z.object({
    username: z.string(),
    password: z.string(),
})
export type LoginRequest = z.infer<typeof LoginRequest>

export const UserResponse = z.object({
    id: Id,
    username: z.string(),
})
export type UserResponse = z.infer<typeof UserResponse>

/** Returned by signup and login. Send `token` as `Authorization: Bearer <token>`. */
export const AuthResponse = z.object({
    token: z.string(),
    expiresAt: IsoDate,
    user: UserResponse,
})
export type AuthResponse = z.infer<typeof AuthResponse>

/** Signup rules, for hints only; the server checks them. Mirrors FantasyCore `SignupRequest`. */
export const usernameLength = { min: 3, max: 30 } as const
export const minimumPasswordLength = 8
