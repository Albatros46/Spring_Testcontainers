package io.github.albatros46.loans.web;

import io.github.albatros46.loans.domain.Loan;
import io.github.albatros46.loans.service.LoanService;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/loans")
public class LoanController {
    private final LoanService loans;

    public LoanController(LoanService loans) {
        this.loans = loans;
    }

    @PostMapping("/{id}/return")
    public LoanResponse giveBack(@PathVariable Long id) {
        Loan loan = loans.giveBack(id);
        return LoanResponse.from(loan);
    }
}
