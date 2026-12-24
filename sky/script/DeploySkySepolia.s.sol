// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.21;

import {Script, console2} from "forge-std/Script.sol";
import {Usds} from "usds/Usds.sol";
import {UsdsJoin} from "usds/UsdsJoin.sol";
import {SUsds} from "susds/SUsds.sol";
import {DssLitePsm} from "dss-lite-psm/DssLitePsm.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {Pocket} from "../src/Pocket.sol";
import {SsrSetter} from "../src/SsrSetter.sol";

interface VatLike {
    function rely(address) external;
    function init(bytes32) external;
    function file(bytes32, uint256) external;
    function file(bytes32, bytes32, uint256) external;
    function slip(bytes32, address, int256) external;
    function grab(bytes32, address, address, address, int256, int256) external;
    function ilks(bytes32) external view returns (uint256, uint256, uint256, uint256, uint256);
}

/**
 * Sky's savings stack on Sepolia from the unmodified upstream sources: dss Vat + Vow, USDS + UsdsJoin,
 * sUSDS, and a USDC LitePSM whose ilk is wired the way DssLitePsmInit wires it on mainnet. The broadcaster
 * stays ward of everything, standing in for Sky governance (the pause proxy).
 *
 *   SKY_OUT  where the address book is written (default deployments/sky-sepolia.json)
 */
contract DeploySkySepolia is Script {
    address constant USDC = 0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238;
    bytes32 constant ILK = "LITE-PSM-USDC-A";

    uint256 constant WAD = 1e18;
    uint256 constant RAY = 1e27;
    uint256 constant RAD = 1e45;

    // 5% a year: the per-second rate from Sky's own rates table.
    uint256 constant SSR = 1000000001547125957863212448;
    uint256 constant LINE = 10_000_000_000 * RAD;
    // USDS pre-minted into the PSM for sellGem; fill() tops it back up as USDC arrives.
    uint256 constant BUF = 1_000_000_000 * WAD;

    function run() external {
        string memory out = vm.envOr("SKY_OUT", string("deployments/sky-sepolia.json"));

        vm.startBroadcast();
        (, address deployer,) = vm.readCallers();

        VatLike vat = VatLike(vm.deployCode("out/vat.sol/Vat.json"));
        // No flapper/flopper: there are no auctions on testnet, and the Vow is only the sink for the
        // system debt sUSDS interest creates, which is what it is on mainnet as well.
        address vow = vm.deployCode("out/vow.sol/Vow.json", abi.encode(address(vat), address(0), address(0)));

        // UsdsDeploy + UsdsInit, minus DaiUsds: there is no DAI here to convert from.
        address usdsImp = address(new Usds());
        Usds usds = Usds(address(new ERC1967Proxy(usdsImp, abi.encodeCall(Usds.initialize, ()))));
        UsdsJoin usdsJoin = new UsdsJoin(address(vat), address(usds));
        usds.rely(address(usdsJoin));

        // SUsdsDeploy + SUsdsInit.
        address sUsdsImp = address(new SUsds(address(usdsJoin), vow));
        SUsds sUsds = SUsds(address(new ERC1967Proxy(sUsdsImp, abi.encodeCall(SUsds.initialize, ()))));
        vat.rely(address(sUsds));
        SsrSetter ssrSetter = new SsrSetter();
        sUsds.rely(address(ssrSetter));
        ssrSetter.set(address(sUsds), SSR);

        // DssLitePsmDeploy + DssLitePsmInit. With a fixed 1:1 price there is no Spotter/pip to poke, so
        // the spot it would poke (RAY) is filed directly; vat.init already leaves rate at RAY, which the
        // PSM requires, so no Jug either.
        vat.file("Line", LINE);
        vat.init(ILK);
        vat.file(ILK, "spot", RAY);
        vat.file(ILK, "line", LINE);

        Pocket pocket = new Pocket();
        DssLitePsm psm = new DssLitePsm(ILK, USDC, address(usdsJoin), address(pocket));
        pocket.hope(USDC, address(psm));

        int256 vink = int256(type(uint256).max / RAY);
        vat.slip(ILK, address(psm), vink);
        vat.grab(ILK, address(psm), address(psm), address(0), vink, 0);

        psm.file("vow", vow);
        psm.file("tin", 0);
        psm.file("tout", 0);
        psm.file("buf", BUF);
        psm.fill();

        vm.stopBroadcast();

        require(sUsds.ssr() == SSR, "ssr");
        require(usds.balanceOf(address(psm)) == BUF, "buf");
        require(psm.tin() == 0 && psm.tout() == 0, "fees");
        require(sUsds.wards(deployer) == 1 && sUsds.wards(address(ssrSetter)) == 0, "sUsds wards");
        require(usds.wards(deployer) == 1 && psm.wards(deployer) == 1 && pocket.wards(deployer) == 1, "wards");

        _write(out, deployer, address(vat), vow, address(usds), usdsImp, address(usdsJoin));
        _writeSky(out, address(sUsds), sUsdsImp, address(ssrSetter), address(psm), address(pocket));

        console2.log("Vat      ", address(vat));
        console2.log("Vow      ", vow);
        console2.log("USDS     ", address(usds));
        console2.log("UsdsJoin ", address(usdsJoin));
        console2.log("sUSDS    ", address(sUsds));
        console2.log("LitePsm  ", address(psm));
        console2.log("Pocket   ", address(pocket));
        console2.log("SsrSetter", address(ssrSetter));
    }

    string constant J = "sky";

    function _write(
        string memory,
        address deployer,
        address vat,
        address vow,
        address usds,
        address usdsImp,
        address usdsJoin
    ) internal {
        vm.serializeUint(J, "chainId", block.chainid);
        vm.serializeAddress(J, "deployer", deployer);
        vm.serializeAddress(J, "USDC", USDC);
        vm.serializeAddress(J, "Vat", vat);
        vm.serializeAddress(J, "Vow", vow);
        vm.serializeAddress(J, "USDS", usds);
        vm.serializeAddress(J, "USDS_IMP", usdsImp);
        vm.serializeAddress(J, "UsdsJoin", usdsJoin);
    }

    function _writeSky(string memory out, address sUsds, address sUsdsImp, address ssrSetter, address psm, address pocket)
        internal
    {
        vm.serializeAddress(J, "sUSDS", sUsds);
        vm.serializeAddress(J, "sUSDS_IMP", sUsdsImp);
        vm.serializeAddress(J, "SsrSetter", ssrSetter);
        vm.serializeAddress(J, "LitePsm", psm);
        vm.serializeAddress(J, "Pocket", pocket);
        vm.serializeBytes32(J, "ilk", ILK);
        vm.serializeUint(J, "ssr", SSR);
        vm.serializeUint(J, "buf", BUF);
        vm.writeJson(vm.serializeUint(J, "Line", LINE), out);
    }
}
