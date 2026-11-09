import FantasyCore
import Vapor

// FantasyCore's API types are plain Codable so the app can use them without
// Vapor. These conformances let routes accept and return them directly.
extension SignupRequest: @retroactive Content {}
extension LoginRequest: @retroactive Content {}
extension UserResponse: @retroactive Content {}
extension AuthResponse: @retroactive Content {}
extension CreateLeagueRequest: @retroactive Content {}
extension JoinLeagueRequest: @retroactive Content {}
extension UpdateSettingsRequest: @retroactive Content {}
extension TeamResponse: @retroactive Content {}
extension LeagueResponse: @retroactive Content {}
extension InvitePreviewResponse: @retroactive Content {}
extension APIErrorResponse: @retroactive Content {}
extension StartSimulationRequest: @retroactive Content {}
extension TournamentResponse: @retroactive Content {}
extension BracketResponse: @retroactive Content {}
extension GameDetailResponse: @retroactive Content {}
extension PlayerListResponse: @retroactive Content {}
extension PlayerDetailResponse: @retroactive Content {}
extension MakePickRequest: @retroactive Content {}
extension DraftResponse: @retroactive Content {}
extension TeamDetailResponse: @retroactive Content {}
extension LineupRequest: @retroactive Content {}
extension DropPlayerRequest: @retroactive Content {}
extension AddPlayerRequest: @retroactive Content {}
extension ClaimOrderRequest: @retroactive Content {}
extension WaiverClaimResponse: @retroactive Content {}
extension WaiversResponse: @retroactive Content {}
extension SimulationStatusResponse: @retroactive Content {}
extension AdvanceSimulationRequest: @retroactive Content {}
extension SetSimulationSpeedRequest: @retroactive Content {}
extension StatCorrectionRequest: @retroactive Content {}
extension StandingsResponse: @retroactive Content {}
extension TeamRoundsResponse: @retroactive Content {}
