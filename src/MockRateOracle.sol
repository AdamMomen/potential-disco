// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/**
 * @title IRateOracle
 * @notice Interface for fetching current floating rates
 */
interface IRateOracle {
    function getRate() external view returns (uint256 rate, uint256 lastUpdate);
    function getRateWithTimestamp() external view returns (uint256 rate, uint256 timestamp);
}

/**
 * @title MockRateOracle
 * @notice Mock oracle for testing - allows manual rate manipulation
 */
contract MockRateOracle is IRateOracle {
    uint256 public rate;
    uint256 public lastUpdate;
    
    function setRate(uint256 _rate) external {
        rate = _rate;
        lastUpdate = block.timestamp;
    }
    
    function setStaleRate(uint256 _rate, uint256 _timestamp) external {
        rate = _rate;
        lastUpdate = _timestamp;
    }
    
    function getRate() external view override returns (uint256, uint256) {
        return (rate, lastUpdate);
    }
    
    function getRateWithTimestamp() external view override returns (uint256, uint256) {
        return (rate, lastUpdate);
    }
}
