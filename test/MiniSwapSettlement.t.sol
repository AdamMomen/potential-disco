// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Test} from "forge-std/Test.sol";
import {MiniSwapSettlement} from "../src/MiniSwapSettlement.sol";
import {MockRateOracle} from "../src/MockRateOracle.sol";

/**
 * @title MiniSwapSettlementTest
 * @notice Test suite for MiniSwapSettlement
 * @dev Tests normal settlement, stale oracle edge case, and rate spike edge case
 */
contract MiniSwapSettlementTest is Test {
    
    MiniSwapSettlement public swap;
    MockRateOracle public oracle;
    
    address partyA = address(0x1);
    address partyB = address(0x2);
    
    uint256 constant NOTIONAL = 1_000_000e18; // 1M tokens
    uint256 constant FIXED_RATE = 500;         // 5% = 500 bps
    uint256 constant DURATION = 90 days;
    
    function setUp() public {
        oracle = new MockRateOracle();
        
        // Deploy swap contract
        swap = new MiniSwapSettlement(
            NOTIONAL,
            FIXED_RATE,
            DURATION,
            partyA,
            partyB,
            address(oracle)
        );
    }
    
    // ============ Normal Settlement Tests ============
    
    function test_NormalSettlement_FloatingHigher() public {
        // Set floating rate at 7% (higher than fixed 5%)
        oracle.setRate(700);
        
        // Warp to maturity
        vm.warp(swap.endTime());
        
        // Party B should owe Party A since floating > fixed
        int256 netPayment = swap.settle();
        
        assertGt(netPayment, 0, "Party B should owe Party A");
        
        (, , uint256 settlementNet, , ) = swap.settlement();
        assertEq(uint256(netPayment), settlementNet, "Net payment should match settlement");
    }
    
    function test_NormalSettlement_FloatingLower() public {
        // Set floating rate at 3% (lower than fixed 5%)
        oracle.setRate(300);
        
        vm.warp(swap.endTime());
        
        // Party A should owe Party B since fixed > floating
        int256 netPayment = swap.settle();
        
        assertLt(netPayment, 0, "Party A should owe Party B");
    }
    
    function test_NormalSettlement_EqualRates() public {
        // Set floating rate equal to fixed (5%)
        oracle.setRate(500);
        
        vm.warp(swap.endTime());
        
        int256 netPayment = swap.settle();
        
        assertEq(netPayment, 0, "Net payment should be zero when rates equal");
    }
    
    function test_RevertIf_NotMatured() public {
        oracle.setRate(700);
        
        vm.expectRevert(MiniSwapSettlement.NotMatured.selector);
        swap.settle();
    }
    
    function test_RevertIf_AlreadySettled() public {
        oracle.setRate(700);
        vm.warp(swap.endTime());
        swap.settle();
        
        vm.expectRevert(MiniSwapSettlement.AlreadySettled.selector);
        swap.settle();
    }
    
    // ============ Edge Case: Stale Oracle ============
    
    function test_StaleOracle_Reverts() public {
        // Set a rate but make it stale (update time is 2 hours ago)
        uint256 staleTime = block.timestamp - 2 hours;
        oracle.setStaleRate(700, staleTime);
        
        vm.warp(swap.endTime());
        
        // Should revert due to stale oracle
        vm.expectRevert(MiniSwapSettlement.StaleOracle.selector);
        swap.settle();
    }
    
    function test_StaleOracle_JustAtThreshold() public {
        // Set rate at exactly the freshness threshold
        uint256 thresholdTime = block.timestamp - swap.FRESHNESS_THRESHOLD();
        oracle.setStaleRate(700, thresholdTime);
        
        vm.warp(swap.endTime());
        
        // Should succeed at exactly the threshold
        int256 netPayment = swap.settle();
        assertGt(netPayment, 0);
    }
    
    // ============ Edge Case: Rate Spike Before Maturity ============
    
    function test_RateSpike_JustBeforeSettlement() public {
        // Normal rate throughout the swap period
        oracle.setRate(400); // 4% floating
        
        // Warp to just before maturity
        vm.warp(swap.endTime() - 1);
        
        // Sudden rate spike to 10%
        oracle.setRate(1000);
        
        // Immediate settlement captures the spike
        vm.warp(swap.endTime());
        
        int256 netPayment = swap.settle();
        
        // Party B owes much more due to the spike
        assertGt(netPayment, 0, "Party B should owe due to spike");
        
        // Calculate expected: floating (1000 bps) - fixed (500 bps) = 500 bps profit for Party A
        // Over 90 days on 1M notional
        uint256 duration = 90 days;
        uint256 expectedProfit = (NOTIONAL * 500 * duration) / (365 days * 10000);
        
        assertApproxEqAbs(uint256(netPayment), expectedProfit, 1e18, "Profit should match rate differential");
    }
    
    function test_RateSpike_ManipulationRisk() public {
        // Demonstrate oracle manipulation scenario
        // 1. Swap starts with stable rate
        oracle.setRate(500);
        
        // 2. Just before maturity, whale manipulates oracle in thin liquidity
        // This could be done via flash loan or large order on DEX
        vm.warp(swap.endTime() - 5 minutes);
        oracle.setRate(2000); // Sudden 4x spike
        
        // 3. Settlement captures manipulated rate
        vm.warp(swap.endTime());
        
        int256 netPayment = swap.settle();
        
        // Huge payout due to manipulation
        assertGt(uint256(netPayment), 0);
        
        // This demonstrates the attack vector documented in TECHNICAL_README.md
    }
    
    // ============ Preview & Utility Tests ============
    
    function test_PreviewSettlement() public {
        oracle.setRate(700);
        
        int256 preview = swap.previewSettlement(700);
        
        vm.warp(swap.endTime());
        int256 actual = swap.settle();
        
        assertEq(preview, actual, "Preview should match actual settlement");
    }
    
    function test_TimeToMaturity() public {
        assertGt(swap.timeToMaturity(), 0);
        
        vm.warp(swap.endTime());
        assertEq(swap.timeToMaturity(), 0);
    }
    
    function test_OracleDataFreshness() public {
        oracle.setRate(700);
        
        (uint256 rate, uint256 lastUpdate, bool isFresh) = swap.getCurrentOracleData();
        
        assertEq(rate, 700);
        assertEq(lastUpdate, block.timestamp);
        assertTrue(isFresh, "Oracle data should be fresh");
    }
}
