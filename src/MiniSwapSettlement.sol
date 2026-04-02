// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {IRateOracle} from "./MockRateOracle.sol";

/**
 * @title MiniSwapSettlement
 * @notice Minimal fixed-vs-floating interest rate swap settlement
 * @dev Models a single-period IRS where Party A pays fixed, Party B pays floating
 */
contract MiniSwapSettlement {
    
    // ============ State ============
    
    uint256 public immutable notional;
    uint256 public immutable fixedRate;     // Fixed rate in basis points (1% = 100)
    uint256 public immutable startTime;
    uint256 public immutable endTime;
    address public immutable partyA;        // Pays fixed
    address public immutable partyB;        // Pays floating
    IRateOracle public immutable oracle;
    
    uint256 public constant FRESHNESS_THRESHOLD = 1 hours;
    uint256 public constant MAX_RATE_CHANGE_BPS = 500; // 5% max change
    uint256 public constant BASIS_POINTS = 10000;
    
    bool public settled;
    Settlement public settlement;
    
    struct Settlement {
        uint256 fixedPayment;
        uint256 floatingPayment;
        uint256 netPayment;     // Positive = B pays A, Negative = A pays B
        uint256 floatingRate;
        uint256 timestamp;
    }
    
    // ============ Events ============
    
    event SwapSettled(
        uint256 fixedPayment,
        uint256 floatingPayment,
        uint256 netPayment,
        uint256 floatingRate,
        address winner
    );
    
    // ============ Errors ============
    
    error NotMatured();
    error AlreadySettled();
    error StaleOracle();
    error InvalidRateChange();
    error InvalidParameters();
    
    // ============ Constructor ============
    
    constructor(
        uint256 _notional,
        uint256 _fixedRateBps,
        uint256 _duration,
        address _partyA,
        address _partyB,
        address _oracle
    ) {
        if (_notional == 0 || _duration == 0) revert InvalidParameters();
        if (_partyA == address(0) || _partyB == address(0) || _oracle == address(0)) 
            revert InvalidParameters();
            
        notional = _notional;
        fixedRate = _fixedRateBps;
        startTime = block.timestamp;
        endTime = block.timestamp + _duration;
        partyA = _partyA;
        partyB = _partyB;
        oracle = IRateOracle(_oracle);
    }
    
    // ============ External Functions ============
    
    /**
     * @notice Settle the swap at maturity
     * @dev Calculates payoff based on fixed vs floating rate differential
     * @return netPayment Amount partyB owes partyA (negative if A owes B)
     */
    function settle() external returns (int256 netPayment) {
        if (block.timestamp < endTime) revert NotMatured();
        if (settled) revert AlreadySettled();
        
        // Fetch oracle data with freshness check
        (uint256 floatingRate, uint256 lastUpdate) = oracle.getRate();
        
        // Edge case protection: stale oracle
        if (block.timestamp - lastUpdate > FRESHNESS_THRESHOLD) {
            revert StaleOracle();
        }
        
        // Calculate time elapsed (in seconds, scaled to year)
        uint256 duration = endTime - startTime;
        
        // Fixed leg: notional * fixedRate * duration / (365 days * BASIS_POINTS)
        uint256 fixedPayment = (notional * fixedRate * duration) / (365 days * BASIS_POINTS);
        
        // Floating leg: notional * floatingRate * duration / (365 days * BASIS_POINTS)
        uint256 floatingPayment = (notional * floatingRate * duration) / (365 days * BASIS_POINTS);
        
        // Net: positive means partyB owes partyA (floating > fixed)
        if (floatingPayment > fixedPayment) {
            netPayment = int256(floatingPayment - fixedPayment);
        } else {
            netPayment = -int256(fixedPayment - floatingPayment);
        }
        
        // Record settlement
        settlement = Settlement({
            fixedPayment: fixedPayment,
            floatingPayment: floatingPayment,
            netPayment: uint256(netPayment > 0 ? uint256(netPayment) : uint256(-netPayment)),
            floatingRate: floatingRate,
            timestamp: block.timestamp
        });
        
        settled = true;
        
        address winner = netPayment > 0 ? partyA : partyB;
        emit SwapSettled(fixedPayment, floatingPayment, settlement.netPayment, floatingRate, winner);
        
        return netPayment;
    }
    
    /**
     * @notice Calculate expected payoff without settling
     * @param _floatingRate Hypothetical floating rate
     * @return netPayment Expected payoff
     */
    function previewSettlement(uint256 _floatingRate) external view returns (int256 netPayment) {
        uint256 duration = endTime - startTime;
        
        uint256 fixedPayment = (notional * fixedRate * duration) / (365 days * BASIS_POINTS);
        uint256 floatingPayment = (notional * _floatingRate * duration) / (365 days * BASIS_POINTS);
        
        if (floatingPayment > fixedPayment) {
            netPayment = int256(floatingPayment - fixedPayment);
        } else {
            netPayment = -int256(fixedPayment - floatingPayment);
        }
        
        return netPayment;
    }
    
    /**
     * @notice Get time remaining until maturity
     */
    function timeToMaturity() external view returns (uint256) {
        if (block.timestamp >= endTime) return 0;
        return endTime - block.timestamp;
    }
    
    /**
     * @notice Get current oracle rate with freshness status
     */
    function getCurrentOracleData() external view returns (uint256 rate, uint256 lastUpdate, bool isFresh) {
        (rate, lastUpdate) = oracle.getRate();
        isFresh = (block.timestamp - lastUpdate) <= FRESHNESS_THRESHOLD;
    }
}
