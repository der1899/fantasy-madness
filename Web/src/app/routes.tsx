import type { RouteObject } from 'react-router'
import { LoginPage } from '@/features/auth/LoginPage'
import { RequireSignedIn } from '@/features/auth/RequireSignedIn'
import { SignupPage } from '@/features/auth/SignupPage'
import { HomePage } from '@/features/home/HomePage'
import { NotFoundPage } from '@/features/home/NotFoundPage'

/** Every screen (docs/Web_Client_Plan.md §1.3). */
export const routes: RouteObject[] = [
    { path: '/login', element: <LoginPage /> },
    { path: '/signup', element: <SignupPage /> },
    {
        element: <RequireSignedIn />,
        children: [{ index: true, element: <HomePage /> }],
    },
    { path: '*', element: <NotFoundPage /> },
]
